#!/usr/bin/env python3
"""Move a shader's large program-scope constant tables into a binary sidecar.

    python3 -I scripts/split_shader_data.py IN.shader OUT.shader [--min-elements 4096]

Writes OUT.shader and OUT.shaderdata. Every `constant T name[N] = {...};` with at
least --min-elements entries (textures, meshes and acceleration data) is packed (16-byte aligned, little endian) into the
sidecar and replaced by a macro that reads the same element type from
`aresData`, a `constant uchar*` threaded into every function that reads a table,
directly or through calls. Entry points receive it at fragment buffer 2.
The first line declares the sidecar's byte length and SHA-256; the renderer
refuses a missing or mismatched file. Table contents and element types are
unchanged, so the shader computes the same values.

Small tables read in hot distance functions stay inline: reading them through
the pointer made ARES compile ~70% slower, while moving only the large tables
leaves compile time, frame time and every output byte unchanged.
"""
import hashlib
import re
import struct
import sys
from pathlib import Path

PARAM = "aresData"
TYPES = {"float": ("f", 1, 4), "float2": ("f", 2, 8), "float4": ("f", 4, 16),
         "int": ("i", 1, 4), "uint": ("I", 1, 4), "uint4": ("I", 4, 16)}
TABLE = re.compile(r"^constant (\w+) (\w+)\[(\d+)\]\s*=\s*\{(.*?)\};[ \t]*$", re.S | re.M)
HEADER = re.compile(r"^(?:fragment |vertex |kernel )?[A-Za-z_][\w<>]*\s+([A-Za-z_]\w*)\(", re.M)


def number(text, kind):
    text = text.strip()
    if kind == "f":
        return float(text.rstrip("fF"))
    value = int(text.rstrip("uU"), 0)
    return value & 0xFFFFFFFF if kind == "I" else value


def pack(type_name, body, count):
    kind, lanes, _ = TYPES[type_name]
    if lanes == 1:
        values = [number(v, kind) for v in body.split(",") if v.strip()]
    else:
        values = []
        for args in re.findall(type_name + r"\(([^()]*)\)", body):
            parts = [number(v, kind) for v in args.split(",")]
            if len(parts) != lanes:
                raise SystemExit(f"{type_name} initializer without {lanes} components")
            values += parts
    if len(values) > count * lanes:
        raise SystemExit("table has more initializers than elements")
    values += [0] * (count * lanes - len(values))  # C zero-fills short initializers
    return struct.pack(f"<{len(values)}{kind}", *values)


def functions(code):
    """Top-level function spans: name -> list of (header start, '(' index, body end)."""
    spans, last_end = [], -1
    keywords = {"if", "for", "while", "switch", "return", "else", "do"}
    for match in HEADER.finditer(code):
        if match.start() <= last_end or match.group(1) in keywords \
                or code[match.start():match.end()].split()[0] in keywords:
            continue
        open_paren = match.end() - 1
        depth, i = 0, open_paren
        while True:
            depth += {"(": 1, ")": -1}.get(code[i], 0)
            if depth == 0:
                break
            i += 1
        brace = i + 1
        while code[brace].isspace():
            brace += 1
        if code[brace] != "{":
            continue  # a declaration or a constant initializer, not a definition
        depth, j = 0, brace
        while True:
            depth += {"{": 1, "}": -1}.get(code[j], 0)
            if depth == 0:
                break
            j += 1
        last_end = j
        spans.append((match.group(1), match.start(), open_paren, i, brace, j))
    return spans


def main():
    args = sys.argv[1:]
    minimum = 4096
    if "--min-elements" in args:
        k = args.index("--min-elements")
        minimum = int(args[k + 1]); del args[k:k + 2]
    source, target = Path(args[0]), Path(args[1])
    code = source.read_text()
    if "shader-paper-data:" in code:
        raise SystemExit("source already uses a data sidecar")

    blob, names, macros = bytearray(), [], []
    def lift(match):
        type_name, name, count, body = match.groups()
        if int(count) < minimum or type_name not in TYPES:
            return match.group(0)
        blob.extend(b"\0" * (-len(blob) % 16))
        offset = len(blob)
        blob.extend(pack(type_name, body, int(count)))
        names.append(name)
        return f"#define {name} ((constant {type_name}*)({PARAM}+{offset}u))"
    code = TABLE.sub(lift, code)
    if not names:
        raise SystemExit("no tables to move")

    spans = functions(code)
    bodies = {}
    for name, *_, brace, end in spans:
        bodies.setdefault(name, []).append(code[brace:end + 1])
    uses = re.compile(r"\b(" + "|".join(names) + r")\b")
    tainted = {n for n, bs in bodies.items() if any(uses.search(b) for b in bs)}
    while True:
        calls = re.compile(r"(?<![\w.])(" + "|".join(sorted(tainted)) + r")\s*\(")
        grown = tainted | {n for n, bs in bodies.items() if any(calls.search(b) for b in bs)}
        if grown == tainted:
            break
        tainted = grown

    entries = {name for name, start, *_ in spans if code.startswith("fragment ", start)}
    calls = re.compile(r"(?<![\w.])(" + "|".join(sorted(tainted)) + r")\s*\(")
    edits = []  # (index, text) insertions, applied back to front
    for name, start, open_paren, close_paren, brace, end in spans:
        if name in tainted:
            # First, so parameters with default arguments stay last.
            empty = code[open_paren + 1:close_paren].strip() == ""
            binding = f" [[buffer(2)]]" if name in entries else ""
            edits.append((open_paren + 1, f"constant uchar* {PARAM}{binding}" + ("" if empty else ",")))
        body = code[brace:end + 1]
        for call in calls.finditer(body):
            start_args = brace + call.end()
            depth, i = 0, start_args - 1
            while True:
                depth += {"(": 1, ")": -1}.get(code[i], 0)
                if depth == 0:
                    break
                i += 1
            empty = code[start_args:i].strip() == ""
            edits.append((start_args, PARAM + ("" if empty else ",")))
    for index, text in sorted(edits, reverse=True):
        code = code[:index] + text + code[index:]
    if "fragment_main" not in tainted:
        raise SystemExit("fragment_main does not read the moved tables")

    data = bytes(blob)
    digest = hashlib.sha256(data).hexdigest()
    declaration = f"// shader-paper-data: {target.stem}.shaderdata {len(data)} {digest}\n"
    target.write_text(declaration + code)
    target.with_suffix(".shaderdata").write_bytes(data)
    print(f"Moved {len(names)} tables ({len(data)} bytes) into {target.with_suffix('.shaderdata').name}; "
          f"{len(tainted)} functions receive {PARAM}; {target.name} is {len(declaration + code)} bytes")


if __name__ == "__main__":
    main()
