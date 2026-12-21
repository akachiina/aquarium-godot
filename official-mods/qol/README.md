# AQUARIUM QoL

An experimental quality-of-life mod for the AQUARIUM port, by Chiina. It keeps the original game intact and adds optional touch and accessibility settings.

## Getting started

The mod comes with the port and is off until you turn it on. Open **MOD MENU**, enable **AQUARIUM QoL**, then restart the game. Settings are under **CONFIG → QoL**. Turning the mod off restores the original presentation and controls without deleting saves or preferences.

- **Touch:** Hold the lower-left edge for Quick Config, the bottom edge near the right for story controls, or the right edge for quick saves. When the ring fills, lift your finger before using the panel. The original controls can be made larger, and you can limit tap-to-advance to the textbox.
- **Display:** Keep the black margins, choose the included white frame, or use a color or image of your own. The original 16:9 picture is not cropped or stretched.
- **Accessibility:** Adjust dialogue size, use a reading palette on the original textbox, or reduce camera shake and flashes. The game's own font and opacity settings are still in CONFIG.
- **Haptics:** Interface and story feedback are separate and off by default. Story vibrations follow selected game effects, not the dialogue text. Support depends on your phone or controller.

## Building the mod

The QoL is an independent package built against the experimental public SDK. Build with Godot 4.8 and the [Mod SDK](../../tools/mod_sdk/README.md), from the repository root:

```sh
godot --headless --editor --path official-mods/qol --import --quit
godot --headless --path official-mods/qol --export-pack 'Mod PCK' /tmp/aquarium-qol.pck
python3 tools/mod_sdk/package_mod.py --manifest official-mods/qol/manifest.json \
  --pck /tmp/aquarium-qol.pck --icon official-mods/qol/icon.png --out /tmp/aquarium-qol.zip
```

Import the ZIP like any other mod, or supply it to the port export helper with `--bundled-mod`. App updates replace an unchanged bundled copy before mods load, without changing whether it is enabled or touching its settings. They do not reinstall removed packages or overwrite unrecognized copies. To update a separately installed copy, disable it, restart, remove only its package, then import the new ZIP and restart after enabling it. Settings are kept.

No original game assets are included. See [Origins](ORIGINS.md) for the frame resources read from your local installation.

The mod code and package icon are licensed under the [MIT License](mod_content/io.github.akachiina.aquarium_qol/LICENSE.txt).
