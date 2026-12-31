# C14. Settings

**Phase C: The Mac app** · UI, 1–2 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **Settings:** a proper Mac Settings window, which C10 made for the shortcuts. Settings about how the app looks and behaves stay on the device. Settings about a project's tools stay on its runner. It includes C7's choice to wrap lines, and C13's themes and list of fonts, with the files in the folder that can't be used.
- **This Mac's runner** has its own part of the window: the addresses it listens on, pairing a new device, and the devices that are paired, which can be revoked. Until now, only the `transom` command could do these.
- **Choosing the settings folder** (§9):
  - Pointing at a folder that already has settings uses them. Pointing at an empty one copies this device's there. When both have some, it asks which to keep.
  - A change made on another device shows here once the folder has it, without a relaunch, a font file added to its `Fonts` folder included. The folder is watched, never polled.
  - Two devices changing different settings at the same time keep both changes. A file that can't be read is left alone, and said to be so.
  - When the folder can't be reached, or iCloud hasn't downloaded it, the last settings go on being used. They're never replaced with the defaults.
  - A setting from the folder never runs anything, since anyone who can write there could change it.

**Done when:** everything that View > Theme and View > Font can do is in the Settings window, two Macs share settings through iCloud Drive, with a change on one showing on the other without a relaunch, and a font that only the folder has is used on both.
