# Kilohertz design

Ribbon is one cycle of a sound wave folded into three overlapping pieces. Its silhouette connects the app icon to the monochrome menu bar mark.

## App icon

Edit [AppIcon.icon](Kilohertz/AppIcon.icon) in Icon Composer. Keep the 1024 × 1024 artwork unmasked. The crest and trough sit in front of the fold and rotate 180° around the center of the canvas. Their rounded ends are 158 units wide. The system supplies the corners, shadows and highlights.

| Layer | sRGB gradient stops in SVG order |
| --- | --- |
| Background | `#FAFDFF` → `#D4DFEF` |
| [Crest](Kilohertz/AppIcon.icon/Assets/Crest.svg) | `#FFB119` → `#FF6820` → `#FF284D` → `#E80E5E` |
| [Fold](Kilohertz/AppIcon.icon/Assets/Fold.svg) | `#CE1644` → `#FB1666` → `#C71ACE` → `#8426FF` → `#340083` |
| [Trough](Kilohertz/AppIcon.icon/Assets/Trough.svg) | `#22EAFD` → `#008DFF` → `#2855FB` → `#4F15C1` |

Use the default, dark, clear and tinted previews to check the two turns of the wave. The middle slope should stay visible even when the colors disappear. Run `swift Tools/RenderIcon.swift` with Xcode 26 or later to regenerate the PNGs in the asset catalog and check the 16, 32 and 128 pixel sizes.

## GitHub artwork

The [README banner](docs/readme/banner.webp) and [social preview](docs/SocialPreview.png) pair the full-color icon with a still of the website’s aurora. Both use the 1024 pixel icon export. The preview is 1280 × 640 pixels. GitHub stores its own copy in the repository’s **Social preview** settings.

The README shows the two popovers from the [original screenshot](docs/Kilohertz.png) as separate images so they can stack on narrow screens.

## Menu bar

[MenuMark.svg](Kilohertz/Assets.xcassets/MenuMark.imageset/MenuMark.svg) is a single filled silhouette on a 20 × 18 point canvas. Its inner valleys are slightly wider for clarity at small sizes. Keep it a template image so macOS can adjust contrast over any wallpaper. The numeric sample rate remains the default.

## Welcome window

The first launch shows one optional window. Use the same live rate label or wave icon as the menu bar, with a pointer that leaves the reading visible. The ribbon colors connect the illustration to the app icon. The surrounding symbols are decorative. Keep them out of the accessibility tree and group each tip with its heading.

Use system text styles, the Mac’s accent color and a native default button. Return continues, while Escape, ⌘W and the close button dismiss the window. Keep the window available from Settings. Let macOS ask for Music access after the introduction and keep playback controls in Music.

## Settings

Use a single native Settings window for infrequent choices. Keep the output picker and automatic switching in the popover. Make Settings available from there with ⌘, and keep changes immediate. Use the same wave mark in the display picker and the menu bar.

Group the controls under General, Audio, Music and Advanced. Give each group an accessible heading. Show login approval or failure next to the switch with a direct route to Login Items. Use the last Music access result so opening Settings never triggers a permission request.

## References

Apple’s [Settings guidelines](https://developer.apple.com/design/human-interface-guidelines/settings) informed the single-pane window title, keyboard shortcut and split between immediate playback controls and persistent preferences.

Apple’s [Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding) and [Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy#Requesting-permission) guidelines informed the short introduction and permission timing. The onboarding reference was reviewed at a 1200 pixel desktop width on 29 December 2026. The native window was checked in light and dark appearances on macOS.

[Apple Human Interface Guidelines · App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons) was reviewed on 28 December 2026 at a 1200 pixel desktop width. The icon grid, layer examples and appearance variants informed the centered composition, full-bleed background and separate foreground shapes. The wave geometry and palette are original to Kilohertz.
