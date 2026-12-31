# Themes

A theme is a JSON file with the editor's colors. Transom's own are here, and both apps come with them. User themes go in the `Themes` folder of Transom's settings folder, which Transom > Show Settings Folder in Finder opens on a Mac. Choose one in Settings, under Themes, or in View > Theme.

This is a whole theme:

```json
{
  "name": "Blue Keywords",
  "appearance": "light",
  "palette": { "orange": "#1040C0" }
}
```

| Field | What it holds |
| --- | --- |
| `name` | Its name, as people see it. Without one, it's the file's name |
| `appearance` | `light` or `dark`: which of the system's appearances it's for. It's the only field that's needed |
| `palette` | Colors by name, each as `#RRGGBB`. The names that Transom's own themes use are `background`, `text`, `cursor`, `red`, `green`, `yellow`, `orange`, `purple`, `teal`, and `gray`, and you can add others |
| `editor` | The color of each part of the editor |
| `syntax` | The color of each kind of code. [`Languages/README.md`](../Languages/README.md) says what each is for |

Whatever a theme leaves out falls back to Transom's built-in theme for that appearance. So changing `orange` as above changes keywords, tags, and everything else that's orange.

A color in `editor` or `syntax` is a palette's name or `#RRGGBB`. After it can come how much it covers what's behind it, such as `cursor 22%`, and in `syntax`, `bold` and `italic`.

## editor

| Name | For |
| --- | --- |
| `background`, `text`, `cursor`, `selection` | What they say |
| `bracket` | The pair of brackets by the cursor, and what stands in for folded lines |
| `currentLine` | Behind the line with the cursor |
| `guide` | Indent guides, the ruler, and the gutter's edge |
| `invisible` | Tabs, spaces, and returns |
| `match` | What a search found |
| `searched` | The part of the text that's searched, when it isn't all of it |
| `gutter`, `lineNumber` | The gutter's background, and the numbers in it |
| `added`, `modified`, `removed` | Git's marks, and the two versions in a comparison |
| `missing` | Stands in for text that's still arriving |
| `error`, `warning`, `information` | Problems in the code |

## Checking one

A file that can't be used, or a value that isn't a color, is listed at the bottom of View > Theme. Transom's own themes have to be whole, and to pass a test of their contrast.
