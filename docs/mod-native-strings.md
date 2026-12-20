# Dynamic native interface strings (experimental)

Use the UI domain of an active mod locale; the base JP/EN choice remains the
source for fallback text, art, layout and audio. These keys are not dialogue IDs:

- `MSG_*`: the untranslated key from the base message catalog, such as
  `MSG_SAVE_INFO_HELP_LOAD`. Preserve the original directives and substitution
  types. Incompatible printf placeholders fall back to the original.
- `save.empty`, `save.help.card.lock`, `save.help.card.unlock`,
  `save.help.sidebar.lock`, `save.help.sidebar.unlock`: save-card and preview
  labels. The original language-specific display positioning stays unchanged.
- `save.chapter.<script>`: the base script identifier in lowercase, excluding
  an English suffix. Save excerpts remain story text; user comments are not
  translated.
- `installer.<msgid>`: the English message identifier from `installer.po`,
  with original formatting preserved. The first-install path remains vanilla
  because user mods are not loaded before the game is installed. Legal text is
  not overridden.
- Help chips accept a semantic key when the call site has one. Legacy chips use
  `help.source.<description>`, the trimmed stock description for the current
  base language. These are source-sensitive compatibility keys, not stable IDs
  across stock language changes. A transient focus owner is never a key.

Text painted into an original atlas is not affected by these lookups.
Run the synthetic smoke test with
`godot --headless --path aquarium-godot --script res://tests/mod_native_strings.gd`.

- `config.assignment.help.<command>`: the original shared command index
  (1–28), used both on hover and while dragging an assignment. The command's
  printed atlas label is unchanged.
- `config.font_color.<swatch>`: the 1-based order of color swatches. Both the
  item title and the selected swatch use this string. If translated text is
  too long, the visual label elides it without changing the hit area; the
  tooltip still shows the full text. Native font family names are unchanged.
- `music.track.<track>.title`: the 0-based row in the original BGM table.
  Applies to the live BGM label in the story/CONFIG sample. Music Mode's
  baked BGM-name atlas is not overridden by this string.

- `aquarium.native.config.help.<row>` addresses a CONFIG button-table row;
  it takes priority over the source-description fallback key.
- `aquarium.native.title.<action>` can supply a title button's accessibility
  label. The visible label is part of the atlas, not this caption.

Localized repair strings come from a previous, consenting launch. Repair
checks the enabled package identity again and reads only the cached data,
not its scripts. If the package changed, was disabled, or enters recovery,
the installer falls back to its native languages.

### Native surfaces

- `config.sample.game` and `config.sample.text.1`…`.5` localize the GAME
  and TEXT examples. TEXT still uses the native typewriter and pause timing.
- `aquarium.native.config.help.<row>` is the shared installed button-table
  index, used in CONFIG, SAVE/LOAD, BACKLOG, story panels, CG and Music Mode.
  Older `help.source.*` addresses still work when no row translation exists.
- `gallery.event.<row>.title`, `music.track.<row>.title` localize catalog
  strings; the latter is also the existing live BGM title key. Patch the
  corresponding atlas separately for titles that are drawn as art.
- `story.returned_previous_choice` localizes the message after going back.
  `aquarium.error.title_repair`, `.opening_menu`, `.story_load` and
  `.save_load` address host recovery copy. The technical error appended to a
  story setup failure is not translated. `aquarium.error.save.*` covers
  `invalid_metadata`, `missing_mod`, `revision`, `invalid_history`,
  `missing_chapter`, `missing_composition`, `composition_revision` and
  `suspend_kept`; this changes no save decision.
- `aquarium.mod_menu.*` covers ordinary manager labels, counts, hints and
  file picker titles. Native OS dialog chrome, executable-package consent
  and safe-mode confirmations, developer diagnostics and legal terms are
  not entrusted to a localization mod. Clean first install cannot activate
  an uninstalled/unapproved translation. Localize **both** active languages'
  source assets if they are different and you want both layouts supported.

UI regions store compact instructions and authored patches. Full RGBA
sheets are composed on demand through the usual UI texture caches; each
installed fingerprint is checked again before applying a region. A full
sheet replacement still counts against the full image budget. Two native
BONUS backdrops live under `original:visual/visual_cgmode.png` and
`original:visual/visual_musicmode.png`, not the system directories.

The installer's title, YES/NO, fallback EXIT text and bilingual section
headings participate on repair, after a locale has been approved. The Japanese
layout exposes its secondary captions as `installer.caption.Game Folder`,
`installer.caption.Language`, and `installer.caption.Install`. The usual EXIT
tab has the word in its artwork: patch `port:installer/pill_system.png` for
that form. The MOD title accessibility caption and its visible off/on artwork
are distinct too. Protected package confirmations are not installer labels.

The detached inventory includes host literal IDs/printf contracts plus keys
resolved from the player's own tables (including save chapter IDs and font
swatches). It doesn't redistribute any installed strings. Maintainers update
the literal snapshot with `python3 tools/mod_sdk/native_messages.py`; SDK
packaging checks it against source. Finding a key does not prove its widget
is visible in a given route, or that a particular translation fits.
