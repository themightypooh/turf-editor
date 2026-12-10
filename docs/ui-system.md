# TURF UI system

The values the picked Home C mockup uses (claude.ai/artifact/9u6x17C1NrQapYaNTrCsgb). Every Godot
screen uses these, so text size, colour and spacing match across Home, the map picker and the editor.
The user has poor eyesight: nothing on screen goes below 18 px, and text keeps at least 4.5:1 contrast.

## Font

Inter (`res://fonts/InterVariable.ttf`, already in `UITheme.font()`). Weights 400, 600, 700.

| Use | Size | Weight |
|---|---|---|
| App name (Home) | 48 px | 700 |
| Big button label (New room, Open map) | 36 px | 700 |
| Popup / panel title | 30 px | 700 |
| Section heading | 22 px | 700 |
| Buttons, inputs, list names | 20 to 22 px | 600 (buttons), 700 (list names) |
| Body and hints | 20 px | 400 |
| Smallest text (meta, status line, captions) | 18 px | 400 |
| Name field in "Name your room" | 28 px | 400 |

Nothing smaller than 18 px. The old `FS_BODY` 13 / `FS_LABEL` 12 / `FS_CAPTION` 11 / `FS_OVERLINE` 10 go.

## Colours

| Token | Hex | Use | Contrast |
|---|---|---|---|
| BG | `#0f1016` | app background, input fill | |
| PANEL | `#1c1e27` | panels, popups, side sheet | |
| CARD | `#252833` | big buttons, list rows | |
| BUTTON | `#30343f` | normal buttons | |
| BUTTON_HOVER | `#3a3f4d` | | |
| TEXT | `#f2f3f6` | main text | 17.1:1 on BG, 15.0:1 on PANEL |
| TEXT2 | `#b8bfcc` | hints, meta | 10.3:1 on BG, 9.0:1 on PANEL, 8.0:1 on CARD |
| LINE | `#6b7385` | borders of every control and card | 3.5:1 on PANEL, 3.1:1 on CARD |
| DIVIDER | `#3a3f4c` | panel edges, dividers (not control borders) | |
| PRIMARY | `#c81a77` | main action fill, white text | 5.4:1 |
| PRIMARY_HOVER | `#d8288a` | | 4.6:1 |
| ACCENT | `#ff3ea5` | icons, selected border, side-sheet edge | |
| SELECTED_BG | `#3a1a2c` | selected row / tool / option, with a 3 px ACCENT border | |
| FOCUS | `#ff8fcf` | 3 px keyboard focus ring, 3 px offset; links | 8.0:1 on PANEL |
| OK | `#3ecf8e` / text `#6fe3aa` | "found", "Saved" | 10.5:1 |
| WARN text | `#ffc46b` | "Heavy" warning | 10.6:1 |
| DANGER text / border | `#ff9a9e` / `#ff7a7f` | Delete | 6.1:1 |

The old `TEXT3` grey (`#6b7282`) is never used for text. Pink fill is only for the one main action on
a screen; selection is SELECTED_BG plus an ACCENT border, never a pink fill.

## Sizes and spacing

Spacing steps: 4, 8, 12, 16, 20, 24, 32, 48 px.

| Thing | Value |
|---|---|
| Normal button / input height | 48 px (editor bars), 56 px (Home, popups) |
| Big action (Open in a side sheet) | 64 px |
| Home big buttons | 360 x 280 px, 3 px LINE border, 32 px padding, icon 72 px, 16 px gap |
| List row (Open... list) | 80 px tall, 3 px border (transparent, ACCENT when picked) |
| Side sheet (Open...) | 560 px wide, full height, 32 px padding, 3 px ACCENT left edge |
| Popup | 640 to 760 px wide, 32 px padding, 2 px LINE border, page dimmed to 78% black behind |
| Corner radius | 8 px controls, 10 px popups and cards |
| Border | 2 px on buttons and inputs, 3 px on big buttons and selected items |
| Home layout | 48 px between the title block, the button row and Open...; 24 px between the two big buttons; status line 32 px from the bottom |
| Smallest click target | 48 x 48 px |
