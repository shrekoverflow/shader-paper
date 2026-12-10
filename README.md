# Shader Paper

Living wallpapers, drawn in Metal.

Shader Paper renders directly from a saved clock—no recorded loops. It animates while your Mac is locked or showing its screen saver, eases to a stop when you return, holds the settled frame while you work, and resumes where it left off next time. **Flight** and **Portal** also follow your Mac's local time on a fixed daily schedule (no location access), refreshing their lighting about once a minute while still: Flight moves through dawn, daylight, sunset, and moonlit clouds; Portal eases into daylight from 06:30 to 09:00 and back to a dark evening studio from 17:00 to 20:30.

https://github.com/user-attachments/assets/ae5789e4-b145-42d4-aa5e-3b1cea606b44

[Download the latest release](https://github.com/shrekoverflow/shader-paper/releases/latest) for Apple Silicon on macOS 26+.

## The collection

The eleven included wallpapers are **Fable 5**, **GPT6-Astra**, **GPT6-Astra-II**, **Ink**, **Light**, **Weather**, **Portal**, **Flight**, **ARES**, **Vigil**, and **Proof**.

**Proof** strikes the [AgentMail](https://agentmail.to/) mark as a proof-finish nickel seal on honed basalt, swept by a swinging softbox, bevel lights, and venetian-blind window light. The relief and slate are ray-cast once per display size; material maps ship in `Proof.shaderdata`.

![Proof](docs/previews/Proof.png)

**Vigil** is a dark particle organism inspired by Kanalo. Over four minutes, a single red particle drifts inward and another briefly turns red inside the current.

![Vigil](docs/previews/Vigil.png)

| Portal | Flight |
| --- | --- |
| ![Portal](docs/previews/Portal.png) | ![Flight](docs/previews/Flight.png) |
| The [WorkOS](https://workos.com/) mark sculpted in bead-blasted magnesium, turning slowly under directional daylight or a dark evening studio with colored edge reflections. | Tiny airliners crossing sunlit cloud banks, leaving fine trails that slowly dissolve. |

| ARES |
| --- |
| ![ARES](docs/previews/ARES.png) |
| A point-down gunmetal sword with crimson energy breathing through the blade, surrounded by curling red mist and flowing sheer silk. Static geometry renders once per display size (~0.2 s at 5K) using `ARES.shaderdata`; on a new Mac or macOS version, one-time GPU compilation takes ~15 s while showing a preview still. |

| Ink | Light | Weather |
| --- | --- | --- |
| ![Ink](docs/previews/Ink.png) | ![Light](docs/previews/Light.png) | ![Weather](docs/previews/Weather.png) |
| Graphite finding paths through paper. | A quiet caustic cast by unseen glass. | Mist passing through a small landscape. |

## Build and run

Requires an Apple Silicon Mac on macOS 26+, Xcode or Command Line Tools, and a Metal device. No package dependencies.

```sh
bash scripts/build.sh
mkdir -p "$HOME/Applications"
rsync -a --delete "build/native/Shader Paper.app/" "$HOME/Applications/Shader Paper.app/"
open "$HOME/Applications/Shader Paper.app"
```

Pick a wallpaper and click **Use as Wallpaper** (it also appears under **System Settings → Wallpaper → Shader Paper**). Selection links the wallpaper and screen saver across all Spaces and displays. **Restore Previous Wallpaper** reverts to your prior setup. Existing Visual Meditation users should follow the [migration notes](docs/migration.md) to avoid duplicate extensions.

This app uses private macOS wallpaper APIs and is experimental; macOS updates may break the extension. Builds default to ad-hoc signing. Pass a Developer ID Application identity via `CODE_SIGN_IDENTITY`; notarization is covered in the [transfer instructions](docs/transfer.md#developer-id-signing-and-notarization).

## Transfer to another Mac

```sh
bash scripts/package.sh
```

Builds, verifies, and writes a versioned ZIP and SHA-256 checksum to `build/distribution/`. Unpack on an Apple Silicon Mac (macOS 26+) and follow the included [transfer instructions](docs/transfer.md). The archive contains the app, extension, and `SIGNING.txt`—no Xcode needed on the target Mac, though managed Macs may restrict it. Packaging does not install, register, or select a wallpaper.

## Development

```sh
bash scripts/test.sh
```

Builds compile and render each shader at two times and aspect ratios. Tests verify clock easing, pause/resume, native-resolution settling, adaptive resolution, idle timer shutdown, and wallpaper selection/restore.

Run `bash scripts/benchmark.sh` to benchmark native rendering across 1440p, 4K, 5K, and attached displays without adaptive downscaling. Results write to `build/native/render-benchmark.json` (GPU time vs. full frame time, excluding the compositor). Benchmarking does not select or install a wallpaper.

| Location | Purpose |
| --- | --- |
| `Sources/App` | Wallpaper gallery and selection |
| `Sources/Extension` | Native wallpaper extension and system lifecycle |
| `Sources/Shared` | Metal renderer, shader library, and saved clock |
| `Resources/shaders` | Self-contained artwork |
| `Resources/Shaders.txt` | Included collection |
| `Tests` | Rendering, motion, and selection checks |

### Rendering and shader contract

- **Frame pacing and resolution:** Renders at native backing resolution targeting 30 fps (15 fps in Low Power Mode), with adaptive downscaling under load and recovery when headroom returns. Once motion settles, the desktop keeps a full native-resolution frame. Lock/unlock eases over 2 s; sleep and Reduce Motion pause immediately. Half-float output converts to SDR.
- **Entry points and buffers:** Shaders expose `vertex_main` and `fragment_main`, receiving a `Float` animation time at fragment buffer 0 and an optional `Float` local hour at buffer 1.
- **Binary data:** Declare `// shader-paper-data: NAME.shaderdata BYTES SHA256` on line 1 to verify and bind data at buffer 2. Use `scripts/split_shader_data.py` to move large constant tables there without changing output.
- **Static cache pass:** Declare `// shader-paper-static: FMT0 [FMT1 [FMT2 [FMT3]]]` in the first five lines to run `fragment_static` once per native display size in 512×512 tiles, with optional data at buffer 2 and `float4(staticWidth, staticHeight, renderWidth, renderHeight)` at buffer 3. `fragment_main` receives that viewport and the cached targets at textures 0–3, including during reduced-resolution animation.
- **GPU cache and thumbnails:** The extension compiles shaders in the background and caches GPU code; build and test tools never write that cache. Thumbnails render via `fragment_main` at fixed noon lighting.

See [architecture](docs/architecture.md) and the [artwork review](docs/studies/README.md).

Shader Paper grew out of [A Visual Meditation on Thinking](https://github.com/kanalo-shrek/a-visual-meditation). Source history and attributions are in [NOTICE.md](NOTICE.md).
