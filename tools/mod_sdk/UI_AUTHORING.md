# Author a localized UI texture

Copy [the starter project](template/) outside the game repository and open its
`project.godot` with Godot 4.8. Run the main scene. The author tool is a local
reference viewer: it displays a PNG in memory, but never saves it, cuts pixels
from it, or adds it to your mod.

1. Open the exact **installed** PNG the game loads, not a differently compressed
   copy or a screenshot. Enter its logical resource ID and the locale your
   mod registers. The tool hashes the original file bytes, not decoded pixels.
2. Drag a rectangle on the reference. Coordinates are in original texture
   pixels, independent of preview zoom. The four numbers are x, y, width,
   height. Start a new selection to change it.
3. Author a transparent PNG from scratch at the displayed width and height.
   Put it inside `mod_content/<mod-id>/` and enter its relative path. Do not
   copy any original game pixels, PACs or fonts into your mod. An `overlay`
   composites the supplied layer over the original region; `replace` replaces
   that region, including transparent pixels. Use `erase` to clear the region
   without adding a PNG. Test both the bounding box
   and the rendering states you intend to cover.
4. Paste the generated call inside `activate(api)`, after your locale
   registration and before its final `return true`. Keep the emitted failure
   check. If the installed original changes, recheck the rectangle and record
   a new fingerprint rather than blindly accepting the mismatch.
5. Update the ID in the manifest, folder name and export resource selection to
   match. Add every authored layer PNG to the **Mod PCK** preset's selected
   resources. Leave the GUI scene and script unselected.

The author viewer launches without game data and the starter entry does not
register any content. Create a test locale before authoring a translation.
The author viewer is not part of the mod pack. Export and package with the
[existing SDK scripts](README.md):

```sh
godot --headless --path /path/to/project --import
godot --headless --path /path/to/project --export-pack 'Mod PCK' /tmp/content.pck
python3 tools/mod_sdk/package_mod.py --manifest /path/to/project/manifest.json \
  --pck /tmp/content.pck --out /tmp/ui-mod.zip
```

Verify a region in-game with a disposable profile and with the mod disabled
as a baseline. This utility does not predict clipping, material, button
states, language fallback, or texture packing.

## List installed sheets and source rectangles

From the extracted SDK root (or source checkout), make a disposable profile and use an isolated copy
of your local installation. The tool reads the selected copies in
`system`, `system-en`, `config` and `config-en`, plus the port's installer art.
In a source checkout use `--path aquarium-godot` instead of `reader-project`.
The detached SDK ships no game artwork. To enumerate installer sheets there,
supply an optional third argument: an absolute directory containing your
locally available port installer art. Otherwise only installed game sheets
are cataloged. The input is never changed and the output must be a new file.

```sh
scratch="$(mktemp -d)"
XDG_DATA_HOME="$scratch/data" XDG_CACHE_HOME="$scratch/cache" \
  godot --headless --path reader-project \
  --script "$PWD/tools/mod_sdk/ui_inventory.gd" -- \
  /absolute/path/to/disposable/game "$scratch/ui-inventory.json"
```

The JSON contains resource IDs, compatibility aliases, PNG dimensions from
the header, and SHA-256 of the exact file bytes. For decoded SPMs it lists
page and chip indices, source rectangles and candidate JP/EN interface sheets.
It uses the standard localized system-sheet convention for those candidates.
A match confirms geometry only, not that the chip is rendered in a given
screen or state. A bad header, unknown image index, missing sheet or
out-of-bounds rectangle stays visible as such. Not all sheets have SPM
metadata and the command does not invent semantic labels for regions, parse
text from the art, or resolve higher-level config/font table bindings.

To spot-check without an original installation, create only a `system`
directory in a temporary input, add any synthetic `example.png` and write
`invalid` to `system/example.spm`. The image ID should be
`original:system/example.png` with its exact SHA-256 (compare with
`sha256sum`), and the SPM status should be `unidentified`.
Keep inventories local; no source path, dialogue, or pixels are written.

## Render a text layer from scratch

The SDK can render new text into a fixed-size PNG without opening or sampling
any original image. Supply the rectangle dimensions from the author tool.
Use text you wrote yourself and, optionally, a local TTF or OTF that you're
allowed to use. The font file is not copied into the mod.

```json
{
  "text": "Synthetic UI",
  "width": 230,
  "height": 48,
  "font_size": 26,
  "padding": 2,
  "align": "center",
  "color": "#662b55",
  "outline": 2,
  "outline_color": "#ffffff"
}
```

Save it as `label.json` and run from the repository root in a graphical
session:

```sh
godot --path tools/mod_sdk/template --audio-driver Dummy \
  --script "$PWD/tools/mod_sdk/make_ui_label.gd" -- \
  /path/to/label.json /path/to/new-layer.png
```

The default background is transparent; add `"fill": "#fff5f7"` for a solid
background. Use `"font": "/absolute/path/font.otf"` to override the default.
Alignment accepts left, center or right, with vertical centering. The tool
rejects a rectangle smaller than the shaped label plus padding and outline
instead of shrinking or clipping it to fit. It rejects existing output paths.
Open the PNG or verify it in-game to confirm typography and coverage. A real
graphical renderer is required; the dummy headless viewport cannot save pixels.

## Validate localized regions

Test your own authored package on a disposable install. Import it, enable
it, restart, select the new interface locale and restart again for localized
art. Verify actual controls in each supported base language, then disable
the package and restart to check the native art and text are restored.
Region counts indicate addressability, not whether a label is visible or
its translated text fits. Headless checks do not establish presented pixels.

The local inventory also describes MOD MENU captions and format arguments,
including story-conflict actions. Translations change captions, not package
or operation identifiers. Trust prompts, first-run setup, legal text, native
OS chrome and arbitrary data supplied by another mod's author are not
covered by these checks.
