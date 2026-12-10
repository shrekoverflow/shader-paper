# Shader Paper

Living wallpapers, drawn in Metal.

Shader Paper moves while your Mac is locked or showing its screen saver, gently settles when you return, and holds its place while you work. Each wallpaper remembers its place and continues from there next time. Flight's sky and Portal's studio lighting also follow your Mac's local time. Flight shifts through dawn, daylight, sunset, and moonlit clouds; Portal shows neutral silver by day and a darker studio at night, with colored edge accents throughout.

https://github.com/user-attachments/assets/ae5789e4-b145-42d4-aa5e-3b1cea606b44

[Download the latest release](https://github.com/shrekoverflow/shader-paper/releases/latest) for Apple Silicon on macOS 26+.

## The collection

The eleven included wallpapers are **Fable 5**, **GPT6-Astra**, **GPT6-Astra-II**, **Ink**, **Light**, **Weather**, **Portal**, **Flight**, **ARES**, **Vigil**, and **Proof**.

**Proof** strikes the [AgentMail](https://agentmail.to/) mark as a proof-finish nickel seal on honed basalt: frosted relief with polished chamfers on a convex mirror field, an engine-turned guilloché ring, a raised rim and a reeded edge. A tall softbox swings behind the seal, so its reflection sweeps across the mirror field; drifting strip and kicker lights trace the bevels, and low window light through venetian blinds glides across the slate and the frosted relief. The relief, materials and slate are ray-cast once per display size; slate, polish, frost and handling-wear maps ship beside the shader in `Proof.shaderdata`.

![Proof](docs/previews/Proof.png)

**Vigil** is a dark particle organism inspired by Kanalo. Across four minutes of animation, a single red particle drifts inward and, later, another briefly turns red inside the current.

![Vigil](docs/previews/Vigil.png)

| Portal | Flight |
| --- | --- |
| ![Portal](docs/previews/Portal.png) | ![Flight](docs/previews/Flight.png) |
| The [WorkOS](https://workos.com/) mark sculpted in magnesium: fine bead-blasted faces, precise chamfers, brushed cut walls, directional daylight with silver and blue edge highlights, a dark evening studio, restrained pink, violet, and blue reflections, and a gentle turn accompanied by a drifting camera. | Tiny airliners crossing sunlit cloud banks, leaving fine trails that slowly dissolve. |

| ARES |
| --- |
| ![ARES](docs/previews/ARES.png) |
| A point-down gunmetal sword with a faceted pommel, a helically carved grip, a pierced keyhole guard, and overlapping flame-shaped blades. Closed 3D steel has broad satin sword faces, hollow-ground shoulders and fins, tapered ring ends, and chased grooves. Finer forged grain, dark crown rims, and selective silver highlights give the steel a stark satin finish. Reference-derived finish and generated microtexture catch slowly sweeping studio glints. Translucent crimson energy breathes through the fuller and blade gaps, with curling pale flares, soft halos, and red light spilling onto the steel. A thin crimson mist slowly curls behind the blade and fins, catching their red light while leaving the steel clear. Sheer crimson silk flows behind the rigid sculpture with traveling folds, sideways curl, and slowly turning crease highlights. Its textures, reflection mesh and acceleration data ship beside the shader in `ARES.shaderdata`. |

| Ink | Light | Weather |
| --- | --- | --- |
| ![Ink](docs/previews/Ink.png) | ![Light](docs/previews/Light.png) | ![Weather](docs/previews/Weather.png) |
| Graphite finding paths through paper. | A quiet caustic cast by unseen glass. | Mist passing through a small landscape. |

ARES renders its unmoving sculpture once per display size into cached textures (about 0.2 s at 5K) and then shades only its moving light, glow, silk and mist each frame. On a new Mac or macOS version it needs about 15 seconds of one-time GPU compilation; the wallpaper shows its preview still meanwhile, and the compiled code is kept in the extension's cache.

The artwork renders directly from its saved time. There is no recorded loop in the native wallpaper app. Once motion settles, its animation timer stops. Flight and Portal refresh their lighting about once a minute while their motion stays still; other wallpapers retain the exact settled frame. Lighting follows an artistic daily schedule, without location access or a sunrise calculation. Portal eases into daylight from 06:30 to 09:00 and back to night from 17:00 to 20:30, using your Mac’s local time. Sleep and inactive surfaces stop these lighting updates too.

## Build and run

Requires an Apple Silicon Mac running macOS 26 or later, Xcode or Command Line Tools with the macOS SDK, and a Metal device. No package dependencies are needed.

```sh
bash scripts/build.sh
mkdir -p "$HOME/Applications"
rsync -a --delete "build/native/Shader Paper.app/" "$HOME/Applications/Shader Paper.app/"
open "$HOME/Applications/Shader Paper.app"
```

Choose a wallpaper and click **Use as Wallpaper**. You can then close the gallery. The collection also appears under **Shader Paper** in **System Settings → Wallpaper**. Selection links the wallpaper and screen saver across all Spaces and displays.

**Restore Previous Wallpaper** restores the selection saved before activation. Existing Visual Meditation users should follow the [migration notes](docs/migration.md) to avoid registering two copies of the same extension.

This app uses private macOS wallpaper interfaces and is experimental: macOS updates may require adapting the extension. Builds default to local ad-hoc signing. You can supply a Developer ID Application identity through `CODE_SIGN_IDENTITY`; notarization is a separate step described in the [transfer instructions](docs/transfer.md#developer-id-signing-and-notarization).

## Transfer to another Mac

```sh
bash scripts/package.sh
```

This builds and verifies the app, then writes a versioned ZIP and SHA-256 checksum under `build/distribution/`. Transfer the ZIP to an Apple Silicon Mac running macOS 26 or later, unpack it, and follow the included [transfer instructions](docs/transfer.md). The archive includes the app, its wallpaper extension, and `SIGNING.txt` identifying the actual signer and stapled notarization ticket result; the destination does not need Xcode to try this build. Managed Macs may restrict the app regardless of signing or notarization.

Packaging does not install, register, or select a wallpaper. Source-build instructions and existing-installation guidance are included in the archive.

## Development

```sh
bash scripts/test.sh
```

Builds compile and render every selected shader at two times and aspect ratios. Tests check clock easing, exact pause and resume, native-resolution settling, measured animation scaling and recovery, retained display frames with no active rendering timer, and wallpaper selection/restore behavior using fixtures.

To measure rendering on your Mac, run `bash scripts/benchmark.sh`. It measures full native rendering for all included wallpapers at 1440p, 4K, 5K, and attached displays' backing resolutions, without adaptive downscaling. The report at `build/native/render-benchmark.json` separates GPU time from complete frame-rendering time; it excludes the display compositor. Benchmarking does not select or install a wallpaper.

| Location | Purpose |
| --- | --- |
| `Sources/App` | Wallpaper gallery and selection |
| `Sources/Extension` | Native wallpaper extension and system lifecycle |
| `Sources/Shared` | Metal renderer, shader library, and saved clock |
| `Resources/shaders` | Self-contained artwork |
| `Resources/Shaders.txt` | Included collection |
| `Tests` | Rendering, motion, and selection checks |

Rendering starts at the display surface's native backing resolution. Animation targets 30 fps, or 15 in Low Power Mode. If measured frame times consistently exceed that budget, the renderer reduces animation resolution and restores detail when sustained headroom returns. Once motion settles, the desktop retains a full native-resolution frame. Lock/unlock changes motion over two seconds. Sleep and Reduce Motion pause immediately. The renderer converts half-float artwork to SDR for display.

Shader entry points are `vertex_main` and `fragment_main`, with a `Float` animation time at fragment buffer 0 and an optional `Float` local hour at fragment buffer 1. A shader may declare a binary data file on its first line (`// shader-paper-data: NAME.shaderdata BYTES SHA256`); it is verified and bound at fragment buffer 2. `scripts/split_shader_data.py` moves large constant tables out of a shader into such a file without changing its output. The extension compiles shaders in the background and saves their GPU code; build and test tools never write that cache. A shader may also opt into a cached native-size pass with `// shader-paper-static: FMT0 [FMT1 [FMT2 [FMT3]]]` in its first five lines. Its `fragment_static` runs once per native size in separate 512×512 GPU tiles, using only optional data at buffer 2 and `float4(staticWidth, staticHeight, renderWidth, renderHeight)` at buffer 3. `fragment_main` receives that viewport and the cached targets at textures 0–3, including during reduced-resolution animation. See architecture for supported formats and memory guidance. Without the declaration, rendering is unchanged. Native frames and build thumbnails use `fragment_main`; thumbnails use fixed noon lighting. See [architecture](docs/architecture.md) and the [artwork review](docs/studies/README.md).

Shader Paper grew out of [A Visual Meditation on Thinking](https://github.com/kanalo-shrek/a-visual-meditation). That project retains the original model experiment. Source history and third-party attributions are documented in [NOTICE.md](NOTICE.md).
