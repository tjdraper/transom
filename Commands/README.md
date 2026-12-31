# Commands

`commands.json` is the one list of commands, which both apps read. The menus, the command palette, and the shortcut settings are made from it, so a command that isn't here isn't anywhere.

It has each menu, with its groups in order. There's a line between two groups. What each command does is each app's own: `Apple/Transom/Commands/CommandActions.swift` has the Mac's.

| Field | What it holds |
| --- | --- |
| `id` | What everything else calls it, the file of changed shortcuts included, so it never changes. Commands that share what they do have the same first part, up to a `.` |
| `title` | Its name, as people see it. It ends in `…` when it asks for something first |
| `value` | Which of several choices it is |
| `where` | The only place it works: `editor`, `tree`, or `viewer`, which shows images, PDFs, and previews. Two commands can have the same shortcut in different ones of these |
| `apple` | Its shortcuts on Mac, iPad, and iPhone. Menus show the first |
| `in` | Which menus of a right click it's in: `editor`, `fileTree`, or `fileTab` |
| `each` | Stands for a command for each `language`, `encoding`, or `lineEnding` |
| `submenu` | In place of an `id`, a menu inside this one, with a `title` and `groups`. Without `groups`, the app fills it, such as with recent projects, themes, or fonts |

## Shortcuts

A shortcut is its keys, joined by `+`, such as `shift+cmd+s`. The file of changed shortcuts in the settings folder uses the same names.

- **Modifiers,** in this order: `ctrl`, `alt`, `shift`, and `cmd`.
- **Keys** are what they type without any modifier. The others are `up`, `down`, `left`, `right`, `home`, `end`, `pageup`, `pagedown`, `return`, `tab`, `space`, `escape`, `delete`, `forwarddelete`, `plus`, and `f1` to `f20`.
- **One needs `ctrl`, `alt`, or `cmd`,** unless it's a function key, or `return` or `tab` with `shift`. Anything else has to go on being typed.

They start from PHPStorm's, as §9 of the [plan](../Plans/HighLevelPlan/00-Info.md) says. [C10](../Plans/HighLevelPlan/20-C10-CommandsMenusAndThePalette.md) lists the commands without one.
