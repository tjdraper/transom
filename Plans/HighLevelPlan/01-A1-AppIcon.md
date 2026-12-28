# A1. App icon

**Phase A: Foundations** · UI, 1 session, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **One icon for Transom,** worked out with you from a few directions. A transom is the window over a door, or the bar between them.
- **Made in Icon Composer** as `Transom.icon`, in light, dark, and tinted appearances. A3 moves it into `Apple/`.
- **Exported for Linux** as an SVG and the PNG sizes the `.desktop` entry, the AppImage, and the Arch package need.
- **It has to read at small sizes:** in the Dock, in Login Items, and in Omarchy's launcher.
- **A one-color mark** from the same drawing, for anywhere a template image is needed.

**Done when:** `Transom.icon` and the Linux exports are in the repository, and you're happy with how the icon looks beside your other apps' icons in the Dock and on a Home Screen.

## Decisions

- **The drawing:** an arched transom window with orange, green, and blue panes, over an open door that shows lines of code. The wall is teal, and the floor is tan.
- **`Icons/GenerateIcons.swift` draws every file** from one geometry. Change the script and run it again, rather than editing its output or saving over `Transom.icon` in Icon Composer.
- **Everything is in `Icons/` for now:** `Transom.icon`, `TransomMark.svg`, and `Linux/`, with the SVG and PNGs from 16 to 512. When A3 moves `Transom.icon`, change the script's path for it too.
- **Xcode allows four groups in an icon,** and `Transom.icon` uses all four. Icon Composer's `ictool` renders more without complaint, so check a change with `actool`.
