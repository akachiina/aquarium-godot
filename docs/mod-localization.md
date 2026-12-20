# Mod localization registry (experimental)

A mod can register new languages for interface text, narrative text, or both.
The registry never calls Godot's global locale setter and does not infer story
language from interface language. The host selects the domain and requested
locale at the call site and provides the existing text as a fallback.

- Use locale tags such as `qaa-XA` for synthetic validation. Lookup uses
  lowercase tags and accepts an underscore as a separator. Tags match exactly;
  missing tags or entries fall back to the caller's text, not a related locale.
- `jp`, `ja`, `en`, and their variants belong to the base game.
- A locale is registered atomically by one owner. The first successful
  registration wins; later registrations under the same canonical tag fail.
  Catalogs are separate for UI and story and contain only translations for that domain.
- UI keys are semantic identifiers, not the display string. Story keys have
  the format `script_id:line_id` and are independent of the displayed line.
  The host must provide stable IDs; do not use translated strings as keys.
- Values are strings; an explicit empty string is different from a missing key.
  The registry changes text only, not voice, timing, or presentation.

Run the isolated synthetic test with:
`godot --headless --path aquarium-godot --script res://tests/mod_locale.gd`.

This test covers the registry, not the selectors, persistence, typography,
game's formatting or rendering. No real PT-BR content is included.
