# Kilohertz icon

Ribbon is one cycle of a sound wave folded into three overlapping pieces. Its silhouette connects the app icon to the monochrome menu bar mark.

## App icon

Edit [AppIcon.icon](Kilohertz/AppIcon.icon) in Icon Composer. Keep the 1024 × 1024 artwork unmasked. The crest and trough sit in front of the fold and rotate 180° around the center of the canvas. Their rounded ends are 158 units wide. The system supplies the corners, shadows and highlights.

| Layer | sRGB gradient stops in SVG order |
| --- | --- |
| Background | `#FAFDFF` → `#D4DFEF` |
| [Crest](Kilohertz/AppIcon.icon/Assets/Crest.svg) | `#FFB119` → `#FF6820` → `#FF284D` → `#E80E5E` |
| [Fold](Kilohertz/AppIcon.icon/Assets/Fold.svg) | `#CE1644` → `#FB1666` → `#C71ACE` → `#8426FF` → `#340083` |
| [Trough](Kilohertz/AppIcon.icon/Assets/Trough.svg) | `#22EAFD` → `#008DFF` → `#2855FB` → `#4F15C1` |

Use the default, dark, clear and tinted previews to check the two turns of the wave. The middle slope should stay visible even when the colors disappear. Run `swift Tools/RenderIcon.swift` with Xcode 26 or later to regenerate the PNGs in the asset catalog and check the 16, 32 and 128 pixel sizes. The README uses the 256 pixel export.

## Menu bar

[MenuMark.svg](Kilohertz/Assets.xcassets/MenuMark.imageset/MenuMark.svg) is a single filled silhouette on a 20 × 18 point canvas. Its inner valleys are slightly wider for clarity at small sizes. Keep it a template image so macOS can adjust contrast over any wallpaper. The numeric sample rate remains the default.

## Reference

[Apple Human Interface Guidelines · App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons) was reviewed on 28 December 2026 at a 1200 pixel desktop width. The icon grid, layer examples and appearance variants informed the centered composition, full-bleed background and separate foreground shapes. The wave geometry and palette are original to Kilohertz.
