# Create and package an AQUARIUM mod

Use Python 3.8+ and **Godot 4.8** with matching export templates. The
portable SDK does not require the game source tree, original assets, or
a modified game to create and package a mod. Run these commands from the
root of the extracted SDK (or from the project checkout):

```sh
python3 tools/mod_sdk/new_mod.py --id org.example.hello --title "Hello" /tmp/my-mod
godot --headless --path /tmp/my-mod --import
godot --headless --path /tmp/my-mod --export-pack 'Mod PCK' /tmp/content.pck
python3 tools/mod_sdk/package_mod.py --manifest /tmp/my-mod/manifest.json \
  --pck /tmp/content.pck --out /tmp/my-mod.zip
```

The starter contains an inert entry point. Edit
`mod_content/org.example.hello/entry.gd` and declare only the capabilities
you use. Add any resources you author to your namespace and the export
preset. The editor project opens a local PNG region-selection tool for UI
authors; that tool is not included in the exported pack. Import your ZIP in
the MOD menu, enable it and restart when prompted. The scaffolder refuses
to overwrite existing projects and does not copy caches or build output.

See the [public API](../../docs/modding-preview.md) and the
[UI author guide](UI_AUTHORING.md). The independent [AQUARIUM QoL mod](https://github.com/akachiina/aquarium-godot/tree/main/official-mods/qol) uses the same packager and experimental public contracts.

Example manifest (the entry script is relative to the mod namespace):

```json
{
  "format": 1,
  "id": "org.example.demo",
  "title": "Example",
  "description": "A short description.",
  "version": "1.0.0",
  "api": "0.4",
  "entry": "entry.gd",
  "dependencies": []
}
```

A dependency is an object such as `{"id":"org.example.provider","min_version":"1.2.0"}`. The runtime accepts a compatible version at or above the minimum within that same major version. A package declaring API 0.5 can set an exclusive upper limit with `"before_version":"1.8.0"`, declare incompatible IDs using `"conflicts":["org.example.other"]`, and supply a display `author`. Declare the lowest API version your mod actually requires; adjust the starter manifest for the contracts your own mod uses. The entry extends `RefCounted` and implements `activate(api) -> bool`.

Add `--icon /path/to/icon.png` to include a PNG up to 512 × 512 and 1 MiB. Only the manifest, PCK and optional icon enter the ZIP. The archive uses the stored method and fixed member order and timestamps; identical input files yield identical ZIP bytes. The tool refuses to overwrite an existing output. It uses the version-matched readers shipped with this SDK, never mounts the PCK, and never runs the mod. Passing validation is not a security guarantee or a substitute for testing the mod in an exported game. Only install and enable mods from sources you trust.

Do not include original PACs, extracted assets, game fonts, credentials, or other private files. An original or licensed redistributable font from the author is different: follow its license and include any required notices. Access original resources at runtime by logical ID through the mod API. Test with a disposable profile and no development-only resources mounted in the game. Authors should keep path-based references under the mod’s namespace rather than relying only on another project’s UID cache.

After exporting your project, run its packager regression:

```sh
python3 tools/mod_sdk/test_package.py --manifest /tmp/my-mod/manifest.json --pck /tmp/content.pck
```

### Build the portable SDK (maintainers only)

```sh
python3 tools/mod_sdk/build_sdk.py /tmp/aquarium-mod-sdk.zip
```

Run this in the source checkout. Hand the **SDK ZIP** to a developer, not
your workspace, their private local game or a compiled executable. The ZIP
only contains the starter project, public contracts, author utilities
and the source readers needed by the utilities. It contains no authored
example mods, media or prebuilt packs. It is distinct from
a player's **mod ZIP**. Other than Godot and Python, no network or package
manager is required. Do not include the SDK in a mod's content PCK.

### Find original narrative anchors

Use the local installation, not redistributed scripts. Run under a
disposable profile so generated graphs stay out of the regular profile:

```sh
# In a source checkout, use aquarium-godot instead of reader-project.
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path reader-project \
  --script "$PWD/tools/mod_sdk/anchors.gd" -- \
  /absolute/path/to/local/installation jp /tmp/new-anchor-catalog.json aqu_01_01
```

Pass multiple chapter IDs if necessary. The JSON records candidate line
and choice IDs and the number of options, without dialogue, captions,
audio or art. Check both JP and EN when offering a variant in both
languages. Only use the IDs your mod needs; no catalog is part of a mod
package.

### Maintainer validation (source checkout)

From a source checkout run:

```sh
python3 tools/mod_sdk/test_detached.py
```

The test verifies reproducible SDK packaging, scaffolds a typed project
outside the checkout, generates a small test resource in a temporary
directory, exports and packages it, and checks that the real host loader
executes its entry and loads the resource. The host runs headless with a
disposable profile. This does not verify rendered pixels, native video or
physical Android input. No fixture package is included in the public SDK.

### Typed reference (0.7 candidate)

Add `--typed` to `new_mod.py` for static checking and editor completion
against the host method signatures and Godot return types. The generated
`author_api.gd` is a thin reference: its methods forward to the live API,
and `ui()` wraps the same live UI factory. It does not implement a
service, mock the game, register a global class or load a second runtime.

The entry contract remains `activate(api) -> bool`; the starter wraps the
supplied host reference inside that entry point. An author may keep using
the dynamic form. Check capabilities before calling methods not available
on the minimum host declared by your manifest. Don't retain references
after the owning package or settings page leaves the applicable lifecycle.
