# MOD MENU UI

The manager uses the INSTALL MENU's procedural wave shader, white sheet geometry,
title typography, section headings, and pill controls via `ui_kit.gd`. It uses
the same existing assets and font licenses as that screen:
[`installation/original_art/ORIGINS.md`](../../installation/original_art/ORIGINS.md)
and [`installation/fonts/LICENSES.md`](../../installation/fonts/LICENSES.md).
The package list uses native Godot buttons for keyboard and controller navigation.
No original game art or fonts were added. The title's MOD button uses the existing
title entrance and hover animation. Its two new sprite states are baked from
licensed fonts, not edited into the original atlas.

A package row can supply an optional `icon: Texture2D` for its details thumbnail.
The menu neither opens files from a package nor mounts a PCK to display an icon.
The host must supply a validated texture; when omitted, the menu shows a MOD mark.

To preview the manager without a game installation:
`godot --path aquarium-godot --script res://tests/mod_menu_preview.gd`.
Add `--headless` and append `-- --test` to run the directed activation check.

The upper tabs and lower navigation tabs follow CONFIG's layout and state
hierarchy (`presentation/pc_tab_group.gd`, `presentation/pc_system_bar.gd`).
CONFIG's original atlas bakes its labels, so the MOD MENU draws top-rounded
tabs with live captions. The shared waves shader uses a pink and blue palette
like CONFIG. Installed manages packages, Diagnostics exposes per-package state,
and Settings owns title visibility and startup recovery. IMPORT and BACK are
global actions in the lower bar.

For mods, use the experimental `api.ui()` factories documented in
[`docs/modding-preview.md`](../../../docs/modding-preview.md). The manager and
these factories share the same implementation; neither requires a mod to
package the host's fonts or images.
