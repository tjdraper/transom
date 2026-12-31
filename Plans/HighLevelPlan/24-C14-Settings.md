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

---

## Progress

- [x] The Settings window: General, Editor, Themes, Fonts, Shortcuts, and Runner
- [x] Choosing the settings folder, following it, and going back to this Mac alone
- [x] Two devices' changes put together, with tests
- [x] A value of its own on one device, for any setting or shortcut (§9)
- [x] This Mac's runner: its addresses, pairing, and paired devices
- [x] Tried in the app with two copies that share a folder on one Mac: a font, a theme, and wrapping changed in one showed in the other, and the folder going away, coming back, and having a broken file. Some of it in dark too
- [x] Two Macs sharing a folder in iCloud Drive, in an installed build
- [ ] **Needs you, later:** a setting changed on both Macs while one is offline. Until then, only tests have put two versions together, and none with iCloud's own conflict versions
- [x] Pairing a device from the Settings window, and revoking it, in an installed build
- [x] A font that only the shared folder has, used on both Macs

**To fix, from trying it:**

- [x] **Add Font is too far from the list of fonts.** It goes right below the last font in the list, and in the same place when the list is empty.
- [x] **Shortcuts don't show whether they're shared or only on this Mac.** Each command gets the same button as every other setting, always showing while a folder is shared. A right click goes on working.
- [x] **Fonts and themes aren't found in a folder that's marked hidden,** as everything is in iCloud Drive inside a folder whose name starts with a dot. Only files and folders whose own names start with a dot should be skipped. Test it with files marked hidden.

## Decisions

- **The app only reads a copy on this device,** in `Settings in use`, which follows the folder in the background. So iCloud never holds up the app, and the last settings stay when the folder is gone or broken, after a relaunch too.
- **A change is kept here first,** and waits for the folder when it can't be written yet. `this-device.json` has what's waiting, which folder was chosen, and the values that are only here.
- **Each file has `changedAt`,** with when each setting in it was last changed. That's how two versions are put together: every change is kept, and the later of two to the same setting wins. The whole list of fonts is one setting.
- **Versions are only put together when a cloud says there are two:** iCloud's conflict versions, and the files that Dropbox and Syncthing name as conflicts. Otherwise what's in the folder wins, so editing a file by hand or restoring an old one works.
- **A shared folder is never made again when it's gone,** since its disk may only be away. A settings file that's gone from it changes nothing either. In the folder on this Mac alone, taking out the file goes back to the first settings.
- **Keeping this Mac's settings over the folder's** puts the folder's in the Trash. Themes and fonts that only the folder has stay.
- **In a folder with other things in it,** Transom offers to make one of its own.
- **Links in `Themes` and `Fonts` aren't followed,** since whoever can write to a shared folder could point one anywhere.
- **Always Select Open File** is now one of the shared settings. It's off until it's turned on again.
- **View > Font > Choose Fonts…** opens the window, in place of the two menus with the list. View > Theme stays.
- **The pairing code is marked as private on the clipboard,** so clipboard managers leave it out.

## Limits

- **A disk or server that never says when a file changes** is read when Transom comes to the front.
- **A download from the cloud that failed** is tried again when something in the folder changes, or when Transom comes to the front.

## For the slices that build on this

- **F2, F3, and G3:** `SettingsValues` has the rules for `changedAt`, and its tests say what two devices come to. Each app has to follow the same ones.
- **C19:** `ChoosingSettingsFolder` asks everything there is to ask about the folder.
