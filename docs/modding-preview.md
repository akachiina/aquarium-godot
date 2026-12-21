# AQUARIUM modding preview

AQUARIUM uses mod API version `0.7` (release candidate) and distribution format `1`,
both independent from the game version. The ZIP layout, explicit opt-in
and `RefCounted.activate(api) -> bool` invocation are the format-1
contract. Game services and authoring are public **preview** contracts.
The scene tree, private properties, native expression clocks and
Event/Replay implementation are not contracts.

A 0.7 host accepts manifests declaring 0.1–0.7. Use the lowest version
that supplies the needed behavior: 0.4 for atlas regions, locale fonts
and native video cues; 0.5 for package constraints, authored campaign
state, existing-choice extensions, native effects and new UI controls;
0.6 for composable narrative edits, explicit conflict resolution and ordering;
0.7 for dependent campaign expansions, installed presentation and local UI feedback.
Check `api.api_version()` and `api.capabilities()`, not the game version.
A capability signals presence, not stability. Detached SDK projects can
opt in to a typed forwarding reference generated from the public host
signatures. The registration ABI is unchanged; no game implementation or
extra host class goes into the package. When replacing a supported
public contract, document its successor, announce deprecation in the
SDK change notes and preserve the existing entry or a compatibility
adapter for a published cycle before dropping that declared version.
An unsafe behavior may be rejected earlier with a diagnostic. No
experimental method has been promoted to a stable 1.x commitment.

A distribution is a stored ZIP containing only `manifest.json` and
`content.pck`, plus an optional `icon.png` (a PNG up to 512 × 512 and 1 MiB).
The manager can show this icon without activating the mod. Use Godot 4.8's resource export, a unique mod namespace
`res://mod_content/<id>/`, and project-specific assets inside that prefix.
The loader accepts the import/export artifacts produced by Godot, does not
replace existing resources, and rejects names shared by another active
pack. Do not reuse an exported resource's UID across packages. Standard
cache metadata from the exporter must not replace the host's version.
Do not export extensions or pack the host APIs with a mod.

Use the [SDK starter project](../tools/mod_sdk/) to create a package.
A minimal manifest looks like this:

```json
{
  "format": 1,
  "id": "org.example.sample",
  "title": "Sample",
  "version": "1.0.0",
  "api": "0.4",
  "entry": "entry.gd",
  "dependencies": []
}
```

A dependency is `{"id":"org.example.other","min_version":"1.0.0"}`.
A dependency must share the minimum's major version. A 0.5 manifest
can add an exclusive `"before_version":"1.4.0"` bound and top-level
`"conflicts":["org.example.other"]`; both enabled participants are
blocked, even for a one-sided declaration. Earlier declarations ignore
these formerly unknown fields. Missing, incompatible and unapproved
dependencies and cycles are diagnosed before mounting. Dependencies
take precedence; 0.6 also supports optional ordering edges and priority
among ready packages. IDs break remaining ties deterministically. The manager shows
the actual load order and optional display `author`, not proof of trust.
The entry script extends
`RefCounted` and implements `activate(api) -> bool`, where true means success.
Its `api` argument supplies experimental `texture_ids()`,
`load_texture(id)` for host-owned logical texture IDs, and exact-versioned
`register_service(name, version, value)` and `service(provider, name, version)`.
Only declared dependencies receive a provider's services. A provider
can offer several integer versions of a service in parallel; consumers
request an exact version. `api.mod_id()` and `api.mod_version()` identify
the installed package, not the host API.
`texture_ids()` and `audio_ids()` also discover PNG and Ogg/WAV
catalog keys in the corresponding installed asset directories.
`load_mod_resource("mod:<provider-id>/<relative-path>")` resolves native
resources in your own package or a declared dependency. `load_texture`
and `load_audio` also accept those names. This is an API contract,
not a restriction on Godot's native ResourceLoader.
`load_audio(id)` gives a native AudioStream; missing assets return null.
`load_native_video("path.ogv")` loads a VideoStream from the mod's own
namespace without routing through VLC. Use a native VideoStreamPlayer
to present it. These catalogs don't yet expose the internal atlases' animation tables as stable contracts.
Use `sprite_ids()` and `load_sprite(id)` for original standing expressions.
The result contains a composed `texture` and its authored pixel `origin`.
Keep the texture while using it instead of decoding it on each frame. Mod scenes, shaders,
resources, tweens and signals use native Godot APIs directly.

Use `read_data()` (returns `{error, data}`) and `write_data(bytes)`
(returns a Godot `Error`) on the main thread for an optional record of up to
1 MiB per mod ID. A missing record returns `ERR_FILE_NOT_FOUND`; an existing
empty record returns `OK`. The mod owns its schema and migrations. Replacing
or removing a package does not remove this record. This is global mod data,
not a narrative checkpoint, and is not rolled back by loading a save.

### Experimental UI kit

`api.ui()` returns factories backed by the same styles and controls as the
MOD manager. The caller owns the nodes, attaches them to its own UI, and
supplies any localized text. This does not register a screen or change the
game's language. Use the usual Godot containers and focus APIs.

```gdscript
var kit = api.ui()
var card: PanelContainer = kit.make_panel()
var rows := VBoxContainer.new()
card.add_child(rows)
rows.add_child(kit.make_title("Mod settings"))
var action: BaseButton = kit.make_button("Apply", _apply)
rows.add_child(action)
# If the mod switches languages, update the existing control:
kit.set_caption(action, "適用", "ja-JP")
```

`make_tab(caption, action, selected)` and `set_tab_selected(tab, selected)`
style a native Button; the caller controls the current tab and its content.
For titles and pills, `ja`, `jp`, and regional variants select Japanese
typography. Other locales use the existing Latin layout, subject to glyph
coverage. Standard Button, Label and BaseButton properties and signals keep
their Godot behavior. The stock game supplies cursor and select feedback on
its SystemSound bus. Register a settings-page factory with `api.register_settings_page(factory)`
during activation. Return a fresh unparented Control when called; the game
parents it, handles the BACK button, and frees it on exit. Use the mod data
API for settings you want to preserve. The installer scripts and their internal properties are
not part of the mod API.

Import does not activate code. The next startup opens only explicitly
enabled packages whose manifest and pack still match the approved contents.
The MOD menu distinguishes the current session from the next start. Packs
cannot be unmounted by Godot. Disabling a package takes effect on restart;
remove it only after it has been disabled and is no longer mounted. The loader
never edits the game installation, settings store or save format. Safe mode
and the startup marker can prevent an early failed activation from repeating.
Use `-- --safe-mods` to skip mounting for this launch. If activation fails partway through boot,
the host rolls back registrations and keeps the guard. The next process
starts without mounting mods and identifies the last attempted package
when known. Existing packs or arbitrary GDScript effects cannot be
undone. To upgrade: disable, restart, remove, import the newer package
with the same ID and explicitly enable it. Its data is retained; its
author owns schema migration.

**Mods are not sandboxed.** A GDScript mod runs in the game's process with
its permissions. Namespaces, compatibility checks, the consent prompt and
safe mode help with accidental conflicts and recovery; none can undo
actions taken by untrusted code. Install and enable code only from sources
you trust. Do not ship assets taken from your PC installation.

In 0.5, `make_theme()` styles ordinary Godot controls.
`make_label(caption)`, `make_section(caption, locale)`, `make_slider()`
and `make_list()` return native, styled controls.
`make_confirmation(title, caption, accepted, canceled)` returns a dialog
that defaults to cancel; the caller parents, opens and frees it. Their theme is shared
by the kit; copy it before local overrides. The settings page uses the
host page lifecycle; custom UI outside that page belongs to the mod.

### Optional asset replacement

Use `api.replace_texture(original_id, "texture.png")` during activation
for a PNG in the mod's own PCK. The replacement must have the same pixel
dimensions as the installed image. The first registered replacement wins
and later attempts return false. The host invalidates prepared texture
references at boot; it never writes the installed PNG. This is a
presentation-only feature and does not create a narrative save dependency.
For baked UI text, `register_ui_regions(locale, asset_id, expected_sha256,
edits)` uses the player's installed atlas locally. Each edit is a
non-overlapping `Rect2i` in source coordinates with a `mode` of
`replace`, `overlay` or `erase`; the first two need an author-owned
`resource` PNG exactly matching that rectangle. A mismatch blocks the
whole atlas and falls back to stock. Exact source SHA-256 values are
installation compatibility guards, not signatures or proof of trust.
This keeps SPM pages, destination rectangles, focus, animations and
click geometry independent of localization. See the
[SDK UI authoring guide](../tools/mod_sdk/UI_AUTHORING.md) for discovery,
PNG generation and inventory.
A locale owner can also register `register_ui_texture(locale, original_id,
"texture.png")` for stock interface art in `system` or `system-en`.
Selection applies these optional images at the next launch; dynamic
labels change immediately. The host does not generate translations of
baked labels. Authors must supply correctly sized art they are allowed
to distribute, not redistributed images extracted from the game.

### Story notifications

Connect to `api.story_event(kind, context)` to observe committed narrative
steps. Events are deferred on the main thread: `enter`, `line`, `choice`,
`restore` and `leave`. The context includes the scene and locale, and
for a beat event its stable identifier. Notifications are observational,
not a way to override or veto advances; speculative reads, lookahead and
save-card workers do not invoke mod code.

### Experimental campaigns and localization

Register an independent campaign in `activate(api)`:

```gdscript
api.register_campaign("demo", "Sample campaign", "intro", {
    "intro": [
        {"id": 10, "type": "line", "text": "A synthetic line.", "next": 1},
        {"id": 20, "type": "choice", "options": [
            {"text": "Continue", "next": 2}, {"text": "Leave", "next": 3}
        ]},
        {"id": 30, "type": "transfer", "chapter": "ending"},
        {"id": 40, "type": "title"}
    ],
    "ending": [
        {"id": 10, "type": "line", "speaker": "Narrator", "text": "Another synthetic line.", "next": 1},
        {"id": 20, "type": "title"}
    ]
})
```

Chapter and campaign names are lowercase ASCII identifiers. Node IDs are
nonnegative integers unique within a chapter; keep them stable. Edges
are zero-based indices in the chapter's array. Selection starts from
the package's **Play** action in MOD MENU. Registered content must use
the existing native story runner; this API does not accept NeXAS opcodes.
A `branch` node takes `choice` (an integer choice ID in this chapter,
or a `chapter:id` string), zero-based `option`, and `yes` and `no` edge
indices. It uses the most recently recorded answer. No answer takes
`no`. The runner re-evaluates the condition when loading or revisiting
earlier choices; mods do not supply script callbacks for conditions.
An optional `presentation` array on each node accepts `fade` and `zoom`
(with integer `percent`, optional `frames` and `wait`) and
`dialogue_window` (with boolean `visible`). A `sprite` event uses an
`asset` from `sprite_ids()` and an integer original standing `place`,
with optional `frames` and `wait`. `remove_sprite` clears that place.
`effect` and `music` accept an installed `original:se/…` or
`original:bgm/…` asset and optional `volume`; `stop_music` accepts
an optional fade duration in frames. These use the game’s audio buses.
See [presentation cues](mod-presentation.md) for trailing cues, sprite
motion and native OGV movies with mandatory posters.
Use `visual_ids()` to discover installed backgrounds and composites.
`background` and `illustration` take a catalog `asset`; illustrations
also take a `layer` (0–255) and optional pixel `x` and `y`.
`remove_illustration` takes that layer. `camera_pan` uses pixel `x` and
`y`, and `crossfade` uses the existing scene compositor. Both accept
optional `frames` and `wait`.

Campaign saves carry the campaign identity and a fingerprint of its
compiled graph. API 0.4 separates display copy from the replay structure;
unchanged story topology, choice indices, conditions and presentation
remain compatible across copy edits. See [save compatibility](mod-save-compatibility.md). A missing or changed required graph blocks loading
before playback, and the normal save rotation cannot overwrite the
blocked record. Re-enable the matching campaign to recover that save.
Native saves need no new metadata. Campaign read progress is separate
from the vanilla progress file. Translation selection is not a graph
dependency: unmatched or unavailable translations fall back to the
campaign's source text.

For mod locales, see [the localization contract](mod-localization.md).
Register with `api.register_locale(tag, title, interface, story)`.
The MOD MENU settings keep independent mod UI and mod campaign
preferences; neither overwrites the base game's language choice.
Native dynamic strings, including system notices, CONFIG help and
save labels, use [documented keys](mod-native-strings.md).
`register_locale_font(tag, domain, resource)` can add a licensed
font from the mod's PCK as a fallback for missing glyphs, not as a
replacement for the native font. The UI and story domains are independent.
A previously opted-in locale can also survive a repair of the game:
the repair menu reads cached installer strings and authored region
PNGs only after rechecking consent and package identity. It does
not run mod code. A clean initial installation has no mod to apply. The first CONFIG
tab also offers the same separate UI preference when mod UI languages
are available. It does not replace CONFIG's native asset labels.
The new control resolves `aquarium.config.mod_interface_language`
and `aquarium.config.source_language`.
The manager uses keys such as `aquarium.mod_menu.installed`,
`aquarium.mod_menu.settings` and `aquarium.mod_menu.back` for its shared
interface labels, with a source fallback for each key. Campaign labels use `<mod-id>/<campaign-id>.title` in the interface
table and story text uses `<mod-id>/<campaign-id>/<chapter>:<node-id>`
(e.g. `org.example.sample/demo/intro:0010`). Choice keys append a
one-based option suffix (e.g. `:0020.1`). A mod can resolve its own
captions via `api.localize_ui(tag, key, source)`.

For the original campaign, `api.register_story_branch(id, title, chapter,
beat, enter_caption, continue_caption, added_line)` registers an opt-in
variant in MOD MENU. It adds a choice after a named original line and
returns to its original successor. The vanilla START graph is untouched.
The branch uses the base graph at runtime, not a second distributed copy.
If the anchor is unavailable in the chosen source, the variant cannot
start. A branch save requires the matching variant.

`api.register_story_variant(id, title, recipes)` groups several
insertions in one opt-in variant. Each recipe is
`{beat, enter, continue, text}` (or replace `text` with up to 16
`lines: [{text, speaker}]`), with optional
`when: {choice, option}` to test a previous stock choice. Both
`beat` and `when.choice` use original `chapter:ordinal` IDs, and
`option` is zero-based. With no recorded match, the original successor
plays without the inserted choice. All anchors and predicates are
checked before start. Duplicate anchors are refused; reordering
recipes does not change save identity.
An insertion can replace the simple text with `nodes`, a local graph
of up to 128 nodes using the campaign node shape. IDs range from 0 to
1023 in the inserted graph. It supports lines, choices, conditions,
presentation and either `return` (rejoin the stock successor) or
`title` (end the added route). An inserted graph cannot use `transfer`;
use independent campaign chapters for standalone traversal.

A 0.5 recipe can append an option to an existing **choice**:
`{beat, option, resume_option, nodes}` (or use `text` instead of
`nodes`). `option` is the caption; `resume_option` chooses the original,
zero-based successor after the inserted route returns. Stock options
keep their order and indices. The vanilla START graph is untouched,
and anchors and successor indices are checked before play. Stacking
variants authored by independent packages is not a public merge contract.

For deterministic run state use `set_state` and `if_state`; see
[save compatibility](mod-save-compatibility.md). This is separate from
global package data. Notifications use the active chapter; speculative
walks and replay do not invoke arbitrary mod hooks.

A story locale with stock script keys can also appear after the two
original options at START/EXTRA (up to four extras). It uses Japanese
as the source: unmodified cues and voices play as before; missing lines
fall back to Japanese. Translated lines are plain text, so Japanese
glyph-specific ruby, pauses and voice-offset markers are not mapped
automatically. The optional `localization.story_layout` capability supports
keys `chapter:ordinal.speaker` (display name only) and
`chapter:ordinal.layout` (native story-line pauses and voice offsets).
The latter is the same translated text with `@n`, `@p` and the unchanged
original `@tNNNN` values. The engine accepts only the original number
of pauses, the same voice times in order, and identical wording (whitespace may differ to allow explicit line breaks).
Unknown commands are not run. The base's voice clip, stage cues, text speed,
glyph style and auto-advance retain their behavior. Legacy plain catalogs
still load, and removing the locale does not prevent restoring the base story.

Use the [SDK packager](../tools/mod_sdk/) to build and validate the
distribution archive locally. The interface pipeline supports source-sheet localization and native
dynamic strings, but this preview does not ship a translation or
claim a label-by-label coverage audit of every original screen. It
does not expose arbitrary stock graph mutations or every native opcode. Godot-native video remains
usable by mod scenes; the original uses VLC as before.

### Validation boundaries

Targeted source tests cover choice conditions, native presentation cues,
variant insertion and replay, campaign saves, missing-mod guards, and
synthetic UI locale changes. The SDK can inventory assets in a locally
supplied installation without packaging the original files.

Physical Android ARM64 execution, its system file picker and touch still
require device validation. The public preview does not contain a game
translation or claim that all original screens have been fully localized.
No prebuilt mods are provided with the SDK.

For granular story operations, dependent campaigns, explicit precedence, compatibility
patches and replay protection, see [Composing native story edits](mod-composition.md).

The [mod settings UI](mod-ui-kit.md) documents the 0.7 footer and notice lifecycle.

### Presentation surfaces (experimental)

Probe `mod.surfaces`, then use `api.target_ids()` and `api.describe(id)` to
discover the targets this host and your declared dependencies expose. A
description lists the contract version and its supported properties, slots,
and actions. A target is not a node path or access to game internals.

- `api.extend(target, operation, factory)` adds a control to a slot.
  Contributions are ordered by resolved mod order, then operation ID.
- `api.patch(target, operation, properties)` changes only the described
  properties. Different properties and identical proposed values compose.
- `api.replace(target, operation, factory, slots)` supplies a view where the
  target supports replacement. List the child slots you want to keep.
  The host still owns the relevant game state and built-in actions.
- `api.publish_slot(name)` lets your declared dependents extend
  `<your-mod-id>/<name>`. Mount their controls into a container with
  `api.mount_slot(name, container, data)` after activation.

Register operations during activation, with an ID unique to your mod.
A factory is a `Callable(context)` returning a fresh, unparented
`Control`, or a `PackedScene` whose root can implement
`configure_mod_surface(context)`. The context includes `target`, `version`,
`properties` and any target-specific `data` or `actions`. The owner of
the screen also owns the created nodes. An unresolved competing patch
or replacement falls back to the native implementation until resolved
in MOD MENU.

### CONFIG pages and story touch policy (experimental)

Use `api.capabilities()` to discover `ui.config_pages` and
`story.touch_policy`. Both are version 1 experimental contracts under API
0.7; always probe before calling them on earlier 0.7 builds.

- Call `api.register_config_page("Short name", make_page)` during activation.
  Each package can contribute one page. The host calls the factory with
  `{"language": "en" | "jp", "host_restore": bool}` and expects a new,
  unparented `Control`.
  Parent your controls inside it; the host owns the surrounding CONFIG
  surface, focus, Back action and page lifetime. Use the UI Kit for
  controls, and keep configuration in the mod's data. Pass a no-argument
  callback as the fourth argument (after version `1`) when the host advertises
  `ui.config_restore` to opt into CONFIG's
  header Restore. It uses the native reset confirmation but calls only the
  selected provider; return `true` after saving defaults to rebuild that page.
  If `host_restore` is false, supply your own control if desired. Stock CONFIG
  Restore still resets only the current stock page. With multiple suppliers
  the host groups their pages under one MODS tab, in resolved load order.
- Call `api.register_story_touch_policy("local_operation_id", read_policy)`.
  The selected reader returns a dictionary: `panel_reveal` is `"native"`
  or `"hold"`, `hold_ms` defaults to 450 and is bounded to 250–1200 ms,
  and `advance` is `"native"` or `"dialogue_only"`. Omitted or invalid
  fields use the native policy. The reader runs from the input path: read
  in-memory preferences only, with no IO, side effects or per-event setup.
  If the host advertises the experimental `story.touch_layout` capability,
  the same reader also accepts `touch_targets: "roomy"` for expanded hit areas
  and shorter flick shortcuts, and `panel_size: "large"` to moderately enlarge
  the original panel artwork and controls in place for touch. The fitted game
  viewport and stock rails remain unchanged for mouse, keyboard, and controller.
  The options are independent. Older experimental `hand` and `panel_layout`
  fields are ignored.

### Optional window frames

Experimental capability: `presentation.window_frames`. A frame is painted
only in the four margins outside the fitted 16:9 game, without an extra
viewport. No frame is painted when the game already uses the entire area.
The vanilla choice restores the host's display settings. The installer
and panic cover keep their own window behavior.

A theme pack doesn't need to claim control of the window. Register a short
local identifier and a lazy style function during activation. For example,
create a mod with `new_mod.py --id test.window_frame.provider --title "Reef"
reef-frame` and use this entry script:

```gdscript
extends RefCounted

func activate(api: RefCounted) -> bool:
	return "presentation.window_frames" in api.capabilities() and api.register_window_frame(
		"reef", "Reef", func() -> Dictionary: return {"color": Color("#247570")})
```

- A style can also supply `"panels": {"left": spine_texture, "right": emblem_texture}`.
  Use any of `top`, `bottom`, `left` and `right`. Use the same static texture
  types and size limits as the background. Each piece is centered and fitted
  inside its own margin, in both the CONFIG preview and the window, with its
  original proportions. Tiny or absent margins omit their decoration. Older
  hosts ignore the panels and still honor the base color or background.
- An optional `"inner_edge": Color` draws a thin rule on the margin side of
  the game edge. It never overlays the 16:9 content, shares the preview
  renderer, and is ignored by hosts without this option. For locally
  sourced art, `api.load_texture(id)` also accepts the
  `port:installer/*.png` IDs listed by `api.ui_texture_ids()`.
- Themes are listed in `api.window_frames()` as copies containing `id`,
  `caption` and `owner`, sorted by the namespaced ID (here
  `test.window_frame.provider/reef`). With no theme selected, a provider
  doesn't change the screen.
- The style is `{"color": Color}` with an optional static `ImageTexture` or
  `CompressedTexture2D` (up to 2048 pixels per side) and `fit` of `"cover"`
  or `"tile"`. Cover fits one image across the window, cropping only the
  image and drawing its exterior regions. Tile repeats the texture in the
  margins. The host does not mount arbitrary nodes supplied as artwork.
- A settings mod can claim the exclusive `window/frame` policy with
  `api.register_window_frame_policy("local_id", read_selection)`. Its reader
  returns `{}` for the original display, a style, or `{"theme": namespaced_id}`.
  Call `api.refresh_window_frame()` after a preference changes. Readers
  are not polled every frame. An unresolved competing policy or a missing
  theme falls back to the original display; resolve competing controllers in
  MOD MENU. Catalog providers don't claim the policy and can coexist.
- `api.make_window_frame_preview(selection, ratio)` uses the same renderer
  in a passive preview control. The game picture is represented by a 16:9
  placeholder, and live game content isn't captured to draw the preview.

### Feedback events (experimental)

Hosts advertising `input.feedback` accept one
`api.register_feedback_listener(callback, 1)` during activation. The
callback receives a copy of an event with `category`, `action`, `input`,
`device` and `detail`. Observers cannot consume input. Controllers carry
their specific device ID; touch, mouse and keyboard use `-1`. The optional
`api.feedback_target()` returns the current input route, or an empty
dictionary when none is available. No input observer runs without a mod
subscribing.

- `interface`: `activate`, `back`, `confirm` or `panel_reveal`. These are
  accepted native actions, not movement or raw button presses. Coverage
  follows the connected menu and story handlers, not arbitrary mod widgets.
- `story`: `screen_shake` marks the start of a live authored camera shake;
  `detail` contains its duration in 60 Hz frames and its integer strength.
  Snap, replay, Skip and save reconstruction do not play this feedback.
- `lifecycle`: `cancel` on focus loss, pause, or a change of actuator;
  `cancel_story` when the story is reconstructed or enters Skip.
  Stop an active effect rather than replaying old events after resume.

Mods own consent, intensity, effect selection and hardware output. They may
use Godot's input vibration methods directly. QoL's two categories default
to off, and its stock effects use short, bounded pulses. Neither the
presence of a joypad nor the engine API can confirm physical rumble support
on a particular device.

`story/sound_effect` is a live SE cue with `detail.id` only when prepared
audio exists. A listener must select explicit known IDs if it vibrates:
an arbitrary sound, expression or effect is not a haptic request.

QoL exposes `api.service("io.github.akachiina.aquarium_qol", "haptics", 1)`
to declared dependents. The returned Callable accepts `(category, pattern)`
and returns whether it started a pulse. Interface patterns are
`activate`, `back`, `confirm`; story patterns are `impact`, `knock`,
`surprise`. Requests honor the player's category settings, the actual input
route, a minimum pulse gap, and the host's live-story gate. They are not
queued, and do not let a client select another device or override intensity.

### Story accessibility policy (experimental)

`api.register_story_accessibility(id, reader, 1)` registers a presentation
policy on `story/accessibility`. The optional fields are `text_scale` (1–1.3),
`reading_palette` (`"original"`, `"dark"`, or `"light"`; recolors the native window without changing its transparency or replacement views),
`reduce_motion`, and `reduce_flashes` (booleans). Use
`api.refresh_story_accessibility()` after a preference change.
Scale is fitted to the available dialogue area; ruby, boxless text, and
authored glyph stretching retain their stock layouts. Motion and flash
options modify only the live stage's rendering: no video changes, graph
rewrites, save changes or removal of scripted waits. With no policy or a
conflict resolved in favor of vanilla, the host keeps the original view.

The old experimental `reading_plate: true` is accepted as a dark-palette fallback when no explicit palette is provided.
