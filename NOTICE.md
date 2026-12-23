# Origins and third-party notices

Shader Paper was extracted from the native wallpaper work developed in [a-visual-meditation](https://github.com/kanalo-shrek/a-visual-meditation) on September 8, 2026.

The original Fable 5 shader was introduced in source commit `11db539`. Its path-filtered history is retained in this repository as commit `60979e3e2e1269eaa406955f3982bc13cf84c33d`, preserving its author, date, and message. Filtering changes the commit hash and retains only that shader; the inherited message also names another artwork that was not imported. The following migration commit relocates Fable 5 without changing its contents.

The native app, both Astra shaders, and the three new studies were uncommitted work at extraction time, so their history starts with this repository's migration commit. The original checkout and model collection remain available separately. This repository has no build dependency on that checkout.

Parts of the wallpaper extension's XPC bridge are adapted from [kageroumado/phosphene](https://github.com/kageroumado/phosphene). The original MIT notice is retained in [LICENSE.phosphene](LICENSE.phosphene) and bundled with the app and extension.

These third-party licenses apply to their respective components. No project-wide license has been added during extraction.

Portal and Flight were added in September 2026. Portal renders the WorkOS symbol as a magnesium sculpture, with an outline adapted from the official mark on the [WorkOS website](https://workos.com/), viewed September 8, 2026. Its material, lighting, and rendering are original procedural artwork, developed from a generated material concept. It is not an official WorkOS wallpaper. Flight is original procedural artwork. Both shaders are self-contained and require no external image assets or textures.

Proof was added in December 2026. It renders the AgentMail symbol as a struck proof-finish seal, with an outline taken from the official mark on the [AgentMail website](https://agentmail.to/), viewed December 9, 2026. Its geometry, materials, and lighting are original procedural artwork. The slate, polish, frost, and wear maps in `Proof.shaderdata` were generated with an image model and processed into tiling data maps. It is not an official AgentMail wallpaper.

Vercel X is an unofficial Metal port of the [Vercel X membership card](https://vercel.com/x/apply), accessed December 12, 2026. The card design, Vercel X mark, and WebGPU shading and motion algorithms come from Vercel's [membership component](https://vercel.com/vc-ap-vercel-marketing/_next/static/immutable/chunks/3ap765bq93l9h.js) and [ChromeBurstRenderer](https://vercel.com/vc-ap-vercel-marketing/_next/static/immutable/chunks/3u0540m8hqqga.js). The bundled lighting data is derived from the site's [Studio Small 08 RGBE map](https://vercel.com/vc-ap-vercel-marketing/_next/static/immutable/media/studio-small-08.rgbe.2si10um_yvnxg.webp), based on [Studio Small 08](https://polyhaven.com/a/studio_small_08) from Poly Haven. The four labels are rasterized from the site’s Geist Mono at weight 550. The wallpaper uses idle motion and omits the site's pointer tracking and introductory reveal.

Watermark was added in December 2026. It shows the Okta aura and the Auth0 shield as watermarks in a sheet of laid paper, with outlines traced from the logos in the header of the [Okta website](https://www.okta.com/), viewed December 12, 2026. `scripts/trace_watermark.py` holds the published path data and the tracing. The paper, light, and rendering are original procedural artwork, and the shader needs no external assets. It is not an official Okta or Auth0 wallpaper.

Perspectives was added in December 2026. It interprets Astra’s portrait of Belisarius as independently moving pieces of silvered glass. The cuts, facial details, armour and light are drawn procedurally in Metal. The shader uses no image assets.

The app icon artwork in `Resources/AppIcon.png` was generated with an image model (GPT-6.2 Sol) from a written brief in December 2026. The build masks it to the macOS icon shape.
