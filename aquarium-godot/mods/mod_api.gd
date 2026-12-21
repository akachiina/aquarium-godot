extends RefCounted
## Experimental game-owned services. Mod code is trusted, not sandboxed.
signal _story_accessibility_changed
signal story_event(kind: String, context: Dictionary)
signal _window_frame_changed

const Surfaces := preload("res://mods/mod_surfaces.gd")
const Manifest := preload("res://mods/mod_manifest.gd")
const Composition := preload("res://mods/mod_story_composition.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const UiRegions := preload("res://mods/ui/mod_ui_regions.gd")
const InstallerArt := preload("res://installation/ui/installer_art.gd")
const TitleActions := preload("res://mods/mod_title_actions.gd")
const ModUi := preload("res://mods/ui/mod_ui.gd")
const EffectsCatalog := preload("res://mods/mod_effect_catalog.gd")
const VisualCatalog := preload("res://mods/mod_visual_catalog.gd")
const StandCatalog := preload("res://installation/stand_catalog.gd")
const StandView := preload("res://story/story_stand_view.gd")
const Assets := preload("res://presentation/game_assets.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const Frame := preload("res://presentation/window_frame.gd")
const API_VERSION := Manifest.API
const MAX_DATA_BYTES := 1024 * 1024

var _id: String
var _game_root: String
var _version: String
var _visible: Dictionary
var _data_path := ""
var _sprite_catalog := {}
var _sprite_view: StandView
var _ui: ModUi
var _locales := Campaigns.Locales.new()
var _registration_open := true
var _settings_page := Callable()
var _config_page := {}
var _title_actions := {}
var _title_slots := TitleActions.MAX_ACTIONS
var _localized_textures := {}
var _visual_overrides := {}
var _locale_fonts := {}
var _services := {}
var _story_operations := {}
var _story_integrations := {}
var _dependency_operations := {}
var _surfaces: WeakRef
var _feedback_listener := Callable()
const Feedback := preload("res://presentation/feedback_events.gd")

## One observer per mod. Events are read-only notifications with no input authority.
func register_feedback_listener(listener: Callable, version := 1) -> bool:
	if not _registration_open or version != 1 or not listener.is_valid() or _feedback_listener.is_valid():
		return false
	_feedback_listener = listener
	return true

## Returns the current input route, or an empty dictionary before a real input.
func feedback_target() -> Dictionary:
	return Feedback.target()


var _frame_catalog := {}
var _frame_providers := {}

func _init(id: String, game_root: String, visible_services: Dictionary = {}, data_root := "", ui_font: Font = null, ui_sound := Callable(), locales: Campaigns.Locales = null, version := "") -> void:
	_id = id
	_version = version
	_game_root = game_root
	_visible = visible_services
	_ui = ModUi.new(ui_font, ui_sound)
	if locales != null:
		_locales = locales
	if not data_root.is_empty() and Manifest.valid_id(id):
		_data_path = data_root.path_join(id).path_join("data.bin")

func api_version() -> String:
	return API_VERSION

func capabilities() -> PackedStringArray:
	return PackedStringArray(Manifest.CAPABILITIES)

func mod_id() -> String:
	return _id

## Installed manifest version; independent of mod API version.
func mod_version() -> String:
	return _version

## Register immutable, independent narrative data during activate(api).
func register_campaign(id: String, title: String, entry: String, chapters: Dictionary) -> bool:
	return _registration_open and Campaigns.register(_id, id, title, entry, chapters, _game_root)

func register_story_branch(id: String, title: String, chapter: String, beat: String,
		enter: String, skip: String, text: String) -> bool:
	return _registration_open and Campaigns.register_branch(_id, id, title, chapter, beat, enter, skip, text)

func register_story_variant(id: String, title: String, recipes: Array) -> bool:
	return _registration_open and Campaigns.register_variant(_id, id, title, recipes, _game_root)

## One named operation on a selectable composition; never applied to START.
func register_story_operation(id: String, spec: Dictionary) -> bool:
	if not _registration_open or _story_operations.has(id) or _story_operations.size() >= 64:
		return false
	var operation := Composition.normalize_operation(_id, id, spec, _visible)
	if operation.is_empty():
		return false
	_story_operations[id] = operation
	return true

## A compatibility author must declare each participant as a dependency.
## Supplying the entire conflict set prevents taking sides in a new group
## when another package is installed.
func register_story_resolution(id: String, contenders: Array, decision: String) -> bool:
	if not _registration_open or _story_integrations.has(id) or _story_integrations.size() >= 32:
		return false
	var resolution := Composition.normalize_resolution(_id, id, contenders, decision, _visible)
	if resolution.is_empty():
		return false
	_story_integrations[id] = resolution
	return true

## Get registered operation IDs of this mod or a declared dependency.
func story_operation_ids(provider := "") -> PackedStringArray:
	var owner := _id if provider.is_empty() else provider
	var source: Dictionary = _story_operations if owner == _id else _dependency_operations.get(owner, {})
	var result := PackedStringArray()
	for operation: Dictionary in source.values():
		result.append(operation.id)
	result.sort()
	return result


## Read stable IDs, not the live graph or another mod's private state.
func story_campaign_ids(provider := "") -> PackedStringArray:
	var owner := _id if provider.is_empty() else provider
	if owner != _id and not _visible.has(owner):
		return PackedStringArray()
	var result := PackedStringArray()
	for entry: Dictionary in Campaigns.entries(owner):
		if not Campaigns.independent_campaign(entry.id).is_empty():
			result.append(entry.id)
	return result


func story_campaign_info(campaign: String) -> Dictionary:
	var owner := campaign.get_slice("/", 0)
	if owner != _id and not _visible.has(owner):
		return {}
	var info := Campaigns.independent_campaign(campaign)
	if info.is_empty():
		return {}
	return {"id": info.id, "title": info.title, "entry": info.entry, "chapters": info.chapters}


func story_anchor_ids(campaign: String, chapter: String) -> PackedStringArray:
	var owner := campaign.get_slice("/", 0)
	if owner != _id and not _visible.has(owner):
		return PackedStringArray()
	return Campaigns.independent_anchors(campaign, chapter)


func register_locale(locale: String, title: String, interface: Dictionary, story: Dictionary) -> bool:
	return _registration_open and _locales.register(_id, locale, title, interface, story)

## Extend glyph coverage for this owner's locale without replacing the
## installed JP/EN font. Keep the licensed mod font in its own PCK.
func register_locale_font(locale: String, domain: String, relative: String) -> bool:
	var tag := Campaigns.Locales.normalize(locale)
	var key := tag + "/" + domain
	if not _registration_open or _locales.owner(tag) != _id or not _locales.supports(domain, tag) \
			or _locale_fonts.has(key):
		return false
	var font := load_mod_resource("mod:" + _id + "/" + relative, "Font") as Font
	if font == null:
		return false
	_locale_fonts[key] = font
	return true

func available_mod_locales(domain: String) -> Array[Dictionary]:
	return _locales.locales(domain)

func localize_ui(locale: String, key: String, source: String) -> String:
	return _locales.resolve_ui(locale, key, source)

## Register a factory, not a node. The MOD MENU asks for a new page
## only when the player chooses to open this mod's settings.
func register_settings_page(factory: Callable) -> bool:
	if not _registration_open or not factory.is_valid() or _settings_page.is_valid():
		return false
	_settings_page = factory
	return true

## Experimental CONFIG contribution. The factory receives a copied presentation context.
func register_config_page(caption: String, factory: Callable, version := 1, restore := Callable()) -> bool:
	var title := caption.strip_edges()
	if not _registration_open or version != 1 or not _config_page.is_empty() or not factory.is_valid() \
			or title.is_empty() or title.length() > 24 or title.contains("\n") or title.contains("\r"):
		return false
	_config_page = {"caption": title, "factory": factory, "restore": restore}
	return true


## Offer a contact-policy reader; the host still owns touch routing and native actions.
func register_story_touch_policy(id: String, reader: Callable, version := 1) -> bool:
	return _register_surface("policy", "story/input", id, version, reader)


## Exclusive optional presentation policy. Saves and narrative timing are not affected.
func register_story_accessibility(id: String, reader: Callable, version := 1) -> bool:
	return _register_surface("policy", "story/accessibility", id, version, reader)


func refresh_story_accessibility() -> void:
	if not _registration_open:
		_story_accessibility_changed.emit()


## Register a lazy, static frame style. Other mods can list it, but registration
## grants no control over which frame the player uses.
func register_window_frame(id: String, caption: String, read_style: Callable, version := 1) -> bool:
	var label := caption.strip_edges()
	if not _registration_open or version != 1 or not id.is_valid_identifier() or id.length() > 32 \
			or label.is_empty() or label.length() > 64 or label.contains("\n") or label.contains("\r") \
			or not read_style.is_valid() or _frame_providers.has(id) or _frame_providers.size() >= 8:
		return false
	_frame_providers[id] = {"caption": label, "read": read_style}
	return true


func window_frames() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var keys := _frame_catalog.keys()
	keys.sort()
	for id: String in keys:
		entries.append({"id": id, "caption": _frame_catalog[id].caption, "owner": _frame_catalog[id].owner})
	return entries


func register_window_frame_policy(id: String, read_selection: Callable, version := 1) -> bool:
	return _register_surface("policy", "window/frame", id, version, read_selection)


## Apply a persisted preference without polling on the rendering path.
func refresh_window_frame() -> void:
	if not _registration_open:
		_window_frame_changed.emit()


## A preview of the same renderer, sized independently from the game window.
func make_window_frame_preview(selection: Dictionary, ratio := 2.3) -> Control:
	var preview := Frame.new()
	var style := _resolve_window_frame(selection)
	preview.configure(style if not style.is_empty() else {"color": Color.BLACK})
	var holder := AspectRatioContainer.new()
	holder.ratio = clampf(ratio, 0.5, 4.0)
	holder.add_child(preview)
	return holder


func _resolve_window_frame(selection: Dictionary) -> Dictionary:
	return _resolve_frame_selection(selection, _frame_catalog)


static func _resolve_frame_selection(selection: Dictionary, catalog: Dictionary) -> Dictionary:
	if selection.is_empty():
		return {}
	if selection.has("theme"):
		var id: Variant = selection.theme
		if not id is String or not catalog.has(id):
			return {}
		var read: Callable = catalog[id].read
		var themed: Variant = read.call() if read.is_valid() else null
		return Frame.normalize(themed) if themed is Dictionary and not themed.is_empty() else {}
	return Frame.normalize(selection)


## Optional shortcut. The host owns its placement, activation and Back path.
func register_title_action(id: String, caption: String, factory: Callable, placement := {}) -> bool:
	if not _registration_open or _title_actions.has(id) or _title_actions.size() >= _title_slots:
		return false
	var entry := TitleActions.normalize(_id, id, caption, factory, placement)
	if entry.is_empty():
		return false
	_title_actions[id] = entry
	return true

## Discover semantic targets visible to this mod, not private scene paths.
func target_ids() -> PackedStringArray:
	var surfaces := _surface_registry()
	return surfaces.target_ids(_id, _visible) if surfaces != null else PackedStringArray()


func describe(target: String) -> Dictionary:
	var surfaces := _surface_registry()
	return surfaces.describe(target, _id, _visible) if surfaces != null else {}


## Register a factory accepting a context Dictionary, or a PackedScene with
## optional configure_mod_surface(context). Factories must return a fresh Control.
func extend(target: String, id: String, factory: Variant, version := 1) -> bool:
	return _register_surface("extend", target, id, version, factory)


## Change named public properties. Competing values fall back to the native value.
func patch(target: String, id: String, properties: Dictionary, version := 1) -> bool:
	return _register_surface("patch", target, id, version, properties)


## A replacement may explicitly expose any of the target's documented child slots.
func replace(target: String, id: String, factory: Variant, slots := PackedStringArray(), version := 1) -> bool:
	return _register_surface("replace", target, id, version, factory, slots)


## Publish mod_id()/name. Only this mod and its declared dependents can discover it.
func publish_slot(name: String, version := 1) -> bool:
	var surfaces := _surface_registry()
	return _registration_open and surfaces != null and surfaces.publish_slot(_id, name, version)


## Mount a slot published by this mod once per parent. Parent owns the contributions.
func mount_slot(name: String, parent: Control, data := {}, version := 1) -> int:
	var surfaces := _surface_registry()
	var target := _id + "/" + name
	if surfaces == null or not name.is_valid_identifier() or surfaces.describe(target, _id, _visible).get("version") != version:
		return 0
	return surfaces.mount(target, parent, {"data": data.duplicate(true)})


func _surface_registry() -> Surfaces:
	return _surfaces.get_ref() as Surfaces if _surfaces != null else null


func _register_surface(kind: String, target: String, id: String, version: int,
		payload: Variant, slots: PackedStringArray = []) -> bool:
	var surfaces := _surface_registry()
	return _registration_open and surfaces != null and surfaces.add(_id, _visible, kind, target, id, version, payload, slots)


func ui() -> ModUi:
	return _ui

## Named compatibility aliases plus discoverable IDs in installed asset
## families. The suffix is a catalog key, never a writable file path.
const TEXTURE_FAMILIES := ["visual", "face", "stand", "system", "system-en"]
const AUDIO_FAMILIES := ["bgm", "se", "voice", "system"]

func texture_ids() -> PackedStringArray:
	return _asset_ids(TEXTURE_FAMILIES, ["png"])

## Source sheets a locale may patch. This returns keys, not source pixels.
func ui_texture_ids() -> PackedStringArray:
	var result := _asset_ids(["system", "system-en", "config", "config-en"], ["png"])
	for path: String in Assets.UI_VISUALS:
		if FileAccess.file_exists(_game_root.path_join(path)):
			result.append("original:" + path)
	for leaf: String in DirAccess.get_files_at(InstallerArt.DIR):
		if _ui_asset_path("port:installer/" + leaf) != "" and leaf.ends_with(".png"):
			result.append("port:installer/" + leaf)
	result.sort()
	return result

func audio_ids() -> PackedStringArray:
	return _asset_ids(AUDIO_FAMILIES, ["ogg", "wav"])

## Optional presentation-only replacement. An authored atlas keeps its
## dimensions; its original resource and its save references are untouched.
func replace_texture(id: String, relative: String) -> bool:
	return _registration_open and _replace_texture(id, relative)

## A best-effort visual replacement. A losing proposal does not abort the
## package or change a narrative save requirement. Use priority only for
## this optional surface; it does not grant authority over story operations.
func register_visual_override(id: String, relative: String, priority := 0) -> bool:
	if not _registration_open or priority < -1000 or priority > 1000 \
			or not _valid_skin_path(relative) or _visual_overrides.size() >= 64:
		return false
	var target := _asset_path(id, TEXTURE_FAMILIES, ["png"])
	if target.is_empty() or not ImageSource.has(target) or _visual_overrides.has(target):
		return false
	_visual_overrides[target] = {"asset": id, "relative": relative, "priority": priority}
	return true


## Match a baked native interface atlas to this mod's own locale. The
## host applies the selected locale once at boot, before UI preparation.
func register_ui_texture(locale: String, id: String, relative: String) -> bool:
	var tag := Campaigns.Locales.normalize(locale)
	if not _registration_open or _locales.owner(tag) != _id or not _locales.supports("ui", tag) \
			or not _valid_skin_path(relative):
		return false
	var target := _ui_asset_path(id)
	if target.is_empty() or not ImageSource.has(target):
		return false
	var textures: Dictionary = _localized_textures.get_or_add(tag, {})
	if textures.has(target):
		return false
	textures[target] = {"relative": relative}
	return true

## A locale may register one exact, non-overlapping recipe per atlas. Each
## rectangle is authored independently of the original pixels.
func register_ui_regions(locale: String, id: String, expected_sha256: String, edits: Array) -> bool:
	var tag := Campaigns.Locales.normalize(locale)
	if not _registration_open or _locales.owner(tag) != _id or not _locales.supports("ui", tag):
		return false
	var target := _ui_asset_path(id)
	if target.is_empty() or not ImageSource.has(target):
		return false
	var normalized := UiRegions.normalize(expected_sha256, edits)
	if normalized.is_empty():
		return false
	var textures: Dictionary = _localized_textures.get_or_add(tag, {})
	if textures.has(target):
		return false
	textures[target] = {"fingerprint": expected_sha256.to_lower(), "edits": normalized}
	return true

func _apply_ui_textures(locale: String) -> int:
	var failed := 0
	var textures: Dictionary = _localized_textures.get(locale, {})
	for target: String in textures:
		var entry: Dictionary = textures[target]
		if entry.has("edits"):
			var composed := UiRegions.prepare(target, entry.fingerprint, entry.edits, _load_png)
			if not composed.ok or not ImageSource.register_skin_reader(_id, target, composed.read, composed.cost, composed.stamp):
				push_warning("Locale atlas %s: %s" % [target.get_file(), composed.get("error", "conflict or memory budget")])
				failed += 1
			else:
				_invalidate_skin(target)
		elif not _replace_path(target, entry.relative):
			failed += 1
	return failed

func _ui_asset_path(id: String) -> String:
	if id.begins_with("original:") and id.trim_prefix("original:") in Assets.UI_VISUALS:
		return _game_root.path_join(id.trim_prefix("original:"))
	var installer := "port:installer/"
	if id.begins_with(installer):
		var leaf := id.trim_prefix(installer)
		if Manifest.relative_path(leaf) and "/" not in leaf and leaf.ends_with(".png"):
			return InstallerArt.DIR + leaf
		return ""
	return _asset_path(id, ["system", "system-en", "config", "config-en"], ["png"])

## The repair menu can replay author-owned region payloads without
## mounting or running the mod. No original or composed sheet is cached.
func _installer_region_payloads(locale: String) -> Dictionary:
	var result := {}
	var byte_count := 0
	var textures: Dictionary = _localized_textures.get(locale, {})
	for target: String in textures:
		var item: Dictionary = textures[target]
		if not target.begins_with(InstallerArt.DIR) or not item.has("edits"):
			continue
		var resources := {}
		var valid := true
		for edit: Dictionary in item.edits:
			if edit.mode == "erase" or resources.has(edit.resource):
				continue
			var patch := _load_png(edit.resource, edit.rect.size)
			if patch == null:
				valid = false
				break
			var bytes := patch.save_png_to_buffer()
			byte_count += bytes.size()
			if byte_count > 4 * 1024 * 1024:
				return result
			resources[edit.resource] = bytes
		if valid:
			result[target.get_file()] = {"fingerprint": item.fingerprint, "edits": item.edits, "resources": resources}
			if result.size() >= 24:
				return result
	return result

func _valid_skin_path(relative: String) -> bool:
	return Manifest.valid_id(_id) and Manifest.relative_path(relative) and relative.ends_with(".png")

func _replace_texture(id: String, relative: String) -> bool:
	return _replace_path(_asset_path(id, TEXTURE_FAMILIES, ["png"]), relative)

func _replace_path(target: String, relative: String) -> bool:
	var extent := ImageSource.size(target) if not target.is_empty() else Vector2i.ZERO
	if extent == Vector2i.ZERO:
		return false
	return _publish_skin(target, _load_png(relative, extent))

func _load_png(relative: String, extent: Vector2i) -> Image:
	if not _valid_skin_path(relative):
		return null
	var source := Manifest.CONTENT_ROOT + _id + "/" + relative
	if not ResourceLoader.exists(source, "Texture2D"):
		return null
	var texture := ResourceLoader.load(source, "Texture2D") as Texture2D
	if texture == null or Vector2i(texture.get_size()) != extent:
		return null
	var image := texture.get_image()
	if image == null or (image.is_compressed() and image.decompress() != OK):
		return null
	image.convert(Image.FORMAT_RGBA8)
	return image

func _publish_skin(target: String, image: Image) -> bool:
	if not ImageSource.register_skin(_id, target, image):
		return false
	_invalidate_skin(target)
	return true

func _invalidate_skin(target: String) -> void:
	Assets.invalidate_image(target)
	Assets.invalidate_image(target.trim_prefix(_game_root + "/"))
	if target.begins_with(InstallerArt.DIR):
		InstallerArt.invalidate_texture(target.get_file().get_basename())

func load_texture(id: String) -> Texture2D:
	if id.begins_with("mod:"):
		return load_mod_resource(id, "Texture2D") as Texture2D
	if id.begins_with("port:installer/"):
		var plate := _ui_asset_path(id)
		return InstallerArt.texture(plate.get_file().get_basename()) if not plate.is_empty() else null
	var path := _asset_path(id, TEXTURE_FAMILIES, ["png"])
	return Assets.ui_image(path) if not path.is_empty() and ImageSource.has(path) else null

func load_audio(id: String) -> AudioStream:
	if id.begins_with("mod:"):
		return load_mod_resource(id, "AudioStream") as AudioStream
	var path := _asset_path(id, AUDIO_FAMILIES, ["ogg", "wav"])
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	return AudioStreamWAV.load_from_file(path) if path.ends_with(".wav") else AudioStreamOggVorbis.load_from_file(path)

## Names for native background and CG layer cues, including composed layers.
func visual_ids() -> PackedStringArray:
	var ids := VisualCatalog.discover(_game_root).keys()
	ids.sort()
	return PackedStringArray(ids)

## Original rule masks and animated emotion sequences available locally.
func rule_ids() -> PackedStringArray:
	return EffectsCatalog.rule_ids(_game_root)

## Readable, installed movie/animation IDs for the original_movie cue.
func movie_ids() -> PackedStringArray:
	var ids := EffectsCatalog.movies(_game_root).keys()
	ids.sort()
	return PackedStringArray(ids)


## Animated original SPM object sequences usable on the native story stage.
func animation_ids(filename_prefix := "") -> PackedStringArray:
	return EffectsCatalog.animation_ids(_game_root, filename_prefix)


func emotion_ids() -> PackedStringArray:
	return EffectsCatalog.emotion_ids(_game_root)


func sprite_ids() -> PackedStringArray:
	var catalog := _original_sprites()
	var result := PackedStringArray()
	for row: Dictionary in catalog.get("rows", []):
		var key := "original:sprite/" + str(row.name)
		if not str(row.name).is_empty() and not result.has(key):
			result.append(key)
	result.sort()
	return result

## Return the composed standing expression and its pixel offset about the
## authored origin. Requires the installed standing asset files.
func load_sprite(id: String) -> Dictionary:
	if not id.begins_with("original:sprite/"):
		return {}
	var catalog := _original_sprites()
	if not catalog.get("ok", false):
		return {}
	var index := StandCatalog.row_named(catalog, id.trim_prefix("original:sprite/"))
	if index < 0:
		return {}
	if _sprite_view == null:
		_sprite_view = StandView.new()
		if not _sprite_view.setup(_game_root):
			_sprite_view = null
			return {}
	var row: Dictionary = catalog.rows[index]
	return _sprite_view.sprite_frame(row.file, row.page)

func _original_sprites() -> Dictionary:
	if _sprite_catalog.is_empty():
		_sprite_catalog = StandCatalog.load_catalog(_game_root)
	return _sprite_catalog

## Resolve engine resources by package ID for this mod or its declared
## dependencies. This is an API namespace contract, not a security sandbox.
func load_mod_resource(id: String, hint := "") -> Resource:
	if not id.begins_with("mod:"):
		return null
	var key := id.trim_prefix("mod:")
	var split_at := key.find("/")
	if split_at <= 0:
		return null
	var provider := key.left(split_at)
	var relative := key.substr(split_at + 1)
	if not Manifest.valid_id(provider) or (provider != _id and not _visible.has(provider)) \
			or not Manifest.relative_path(relative):
		return null
	var path := Manifest.CONTENT_ROOT + provider + "/" + relative
	return ResourceLoader.load(path, hint) if ResourceLoader.exists(path, hint) else null

## A VideoStream can be assigned to Godot's VideoStreamPlayer. Mods can also
## use Godot's native APIs directly; VLC stays on the original WMV path.
func load_native_video(relative: String) -> VideoStream:
	if not Manifest.valid_id(_id) or not Manifest.relative_path(relative) or relative.get_extension() != "ogv":
		return null
	return load_mod_resource("mod:" + _id + "/" + relative, "VideoStream") as VideoStream

func _asset_ids(families: Array, extensions: Array) -> PackedStringArray:
	var result := PackedStringArray()
	for id: String in Assets.PATHS:
		if Assets.PATHS[id].get_extension() in extensions:
			result.append("original:" + id)
	for family: String in families:
		var folder := _game_root.path_join(family)
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file: String in DirAccess.get_files_at(folder):
			if Manifest.relative_path(file) and file.get_extension() in extensions:
				result.append("original:" + family + "/" + file)
	result.sort()
	return result

func _asset_path(id: String, families: Array, extensions: Array) -> String:
	if not id.begins_with("original:"):
		return ""
	var key := id.trim_prefix("original:")
	var relative: String = Assets.PATHS.get(key, key)
	var parts := relative.split("/")
	if parts.size() != 2 or parts[0] not in families or not Manifest.relative_path(relative) \
			or relative.get_extension() not in extensions:
		return ""
	return _game_root.path_join(relative)

## One opaque, mod-versioned record outside the game's saves and packages.
## A missing record is distinguishable from an empty one or an I/O failure.
func read_data() -> Dictionary:
	if _data_path.is_empty():
		return {"error": ERR_UNAVAILABLE, "data": PackedByteArray()}
	var file := FileAccess.open(_data_path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error(), "data": PackedByteArray()}
	var size := file.get_length()
	if size > MAX_DATA_BYTES:
		return {"error": ERR_FILE_CORRUPT, "data": PackedByteArray()}
	var bytes := file.get_buffer(size)
	if bytes.size() != size or file.get_error() != OK:
		return {"error": ERR_FILE_CANT_READ, "data": PackedByteArray()}
	return {"error": OK, "data": bytes}

## Replace only after a successful write. Call on the main thread.
func write_data(bytes: PackedByteArray) -> Error:
	if _data_path.is_empty():
		return ERR_UNAVAILABLE
	if bytes.size() > MAX_DATA_BYTES:
		return ERR_INVALID_PARAMETER
	var error := DirAccess.make_dir_recursive_absolute(_data_path.get_base_dir())
	if error != OK:
		return error
	var temporary := _data_path + ".%d.partial" % OS.get_process_id()
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_buffer(bytes)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if written and write_error == OK:
		error = DirAccess.rename_absolute(temporary, _data_path)
		if error == OK:
			return OK
	else:
		error = write_error if write_error != OK else ERR_FILE_CANT_WRITE
	DirAccess.remove_absolute(temporary)
	return error

## Services are namespaced by the registering mod, and visible only to
## declared dependents that are activated after it. Version is service-owned.
func register_service(name: String, version: int, service: Variant) -> bool:
	if name.is_empty() or not name.is_valid_identifier() or version < 1 or service == null:
		return false
	var versions: Dictionary = _services.get_or_add(name, {})
	if versions.has(version):
		return false
	versions[version] = service
	return true

## Map a declared dependency's public service names to available exact versions.
## This advertises availability, not the service's private object or method list.
func service_contracts(provider: String) -> Dictionary:
	var source: Dictionary = _services if provider == _id else _visible.get(provider, {})
	var result := {}
	var names := source.keys()
	names.sort()
	for name: String in names:
		var versions: Array = source[name].keys()
		versions.sort()
		result[name] = PackedInt64Array(versions)
	return result


func service(provider: String, name: String, version: int) -> Variant:
	var candidate: Dictionary = _visible.get(provider, {}).get(name, {})
	return candidate.get(version)
