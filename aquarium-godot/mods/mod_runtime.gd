extends RefCounted
signal window_frame_changed
signal story_accessibility_changed
## Mod installation, consent and boot recovery. Separate from game settings
## and saves. Godot packs cannot be unmounted, so changes apply on restart.
const Manifest := preload("res://mods/mod_manifest.gd")
const Package := preload("res://mods/mod_package.gd")
const BundleHistory := preload("res://mods/mod_bundle_history.gd")
const Composition := preload("res://mods/mod_story_composition.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const InstallerLocale := preload("res://mods/ui/mod_installer_locale.gd")
const TitleActions := preload("res://mods/mod_title_actions.gd")
const Surfaces := preload("res://mods/mod_surfaces.gd")
const Settings := preload("res://config/settings.gd")
const Api := preload("res://mods/mod_api.gd")

var surfaces := Surfaces.new()
var locales := Campaigns.Locales.new()
var _root: String
var _game_root: String
var _ui_font: Callable
var _ui_sound: Callable
var _ui_settings: Settings
var _state := ConfigFile.new()
var _frame_catalog := {}
var _entries := {}
var _issues := {}
var _claimed := {}
var _mounted := {}
var _icons := {}
var _load_order: Array[String] = []
var _visual_diagnostics := {}
var _ordering := {}
var _story_source := Callable()
var _story_results := {}
var _activation_failed := false
var _starting := false
var _attempted := false
var _can_store := true
var recovered := false

func _init(root := "user://mods", game_root := "user://game", ui_font := Callable(), ui_sound := Callable(), ui_settings: Settings = null) -> void:
	_root = root
	_game_root = game_root
	_ui_font = ui_font
	_ui_sound = ui_sound
	_ui_settings = ui_settings
	var file := _root.path_join("state.cfg")
	_can_store = not FileAccess.file_exists(file) or _state.load(file) == OK

func import_package(filename: String) -> Dictionary:
	var source := FileAccess.open(filename, FileAccess.READ)
	var distribution := Package.inspect_zip(source)
	if not distribution.ok:
		return distribution
	var manifest: Dictionary = distribution.manifest
	var target := _folder(manifest.id)
	if DirAccess.dir_exists_absolute(target):
		return Manifest.fail("This mod is already installed. Disable and remove it before replacing it.")
	var pending := _root.path_join("import-%d" % OS.get_process_id())
	var staged := _stage_package(source, distribution, pending)
	if not staged.ok:
		return staged
	if DirAccess.make_dir_recursive_absolute(_root.path_join("packages")) != OK \
			or DirAccess.rename_absolute(pending, target) != OK:
		_discard(pending)
		return Manifest.fail("Could not finish installing the mod.")
	return {"ok": true, "id": manifest.id}


func _stage_package(source: FileAccess, distribution: Dictionary, pending: String) -> Dictionary:
	if DirAccess.dir_exists_absolute(pending) or DirAccess.make_dir_recursive_absolute(pending) != OK:
		return Manifest.fail("Could not prepare a mod import folder.")
	var packed := pending.path_join("content.pck")
	if not Package.copy_member(source, distribution.pack, packed):
		_discard(pending)
		return Manifest.fail("Could not copy the mod pack.")
	var check := Package.inspect_pack(packed, distribution.manifest)
	if not check.ok:
		_discard(pending)
		return check
	var file := FileAccess.open(pending.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		_discard(pending)
		return Manifest.fail("Could not save the mod manifest.")
	file.store_string(distribution.text)
	var written := file.get_error() == OK
	file.close()
	if written and not distribution.icon.is_empty():
		var icon_file := FileAccess.open(pending.path_join("icon.png"), FileAccess.WRITE)
		written = icon_file != null and icon_file.store_buffer(distribution.icon)
		if icon_file != null:
			icon_file.close()
	if not written:
		_discard(pending)
		return Manifest.fail("Could not finish staging the mod.")
	return {"ok": true}


## Update only unchanged app-bundled packages before any pack is mounted.
## An explicit removal or unknown third-party variant always wins.
func seed_bundled_packages(directory := "res://bundled_mods") -> PackedStringArray:
	var added := PackedStringArray()
	if _attempted or not _can_store or is_safe_mode() or FileAccess.file_exists(_marker()):
		return added
	var files := DirAccess.get_files_at(directory)
	files.sort()
	for filename: String in files:
		if not filename.ends_with(".zip"):
			continue
		var source := FileAccess.open(directory.path_join(filename), FileAccess.READ)
		var packed := Package.inspect_zip(source)
		if not packed.ok:
			continue
		var id: String = packed.manifest.id
		if not _recover_bundle_swap(id):
			continue
		var seen := _state.has_section_key("bundled", id)
		var target := _folder(id)
		if DirAccess.dir_exists_absolute(target):
			if seen:
				_update_bundle(source, packed)
			else:
				_set_state("bundled", id, true)
		elif not seen and import_package(directory.path_join(filename)).ok:
			var fingerprint := _bundle_fingerprint(target)
			if not fingerprint.is_empty():
				_set_state("bundled", id, fingerprint)
			added.append(str(packed.manifest.title))
	return added


func _update_bundle(source: FileAccess, packed: Dictionary) -> void:
	var id: String = packed.manifest.id
	var target := _folder(id)
	var current := _installed(id)
	if not current.ok or Manifest.compare_versions(packed.manifest.version, current.version) <= 0:
		return
	var digest := _digest(id)
	var fingerprint := _bundle_fingerprint(target, digest)
	var recorded: Variant = _state.get_value("bundled", id, false)
	var owned: bool = (recorded is String and recorded == fingerprint) \
			or (recorded is bool and recorded and BundleHistory.matches(id, fingerprint))
	if fingerprint.is_empty() or not owned:
		return
	var consent := str(_state.get_value("enabled", id, ""))
	if not consent.is_empty() and consent != digest:
		return
	var pending := _root.path_join("bundle-next-" + id)
	var backup := _root.path_join("bundle-previous-" + id)
	if not _stage_package(source, packed, pending).ok:
		return
	var replacement := _bundle_fingerprint(pending)
	var new_consent := "" if consent.is_empty() else replacement.get_slice(":", 0) + ":" + replacement.get_slice(":", 1)
	if replacement.is_empty() or DirAccess.rename_absolute(target, backup) != OK:
		_discard(pending)
		return
	if DirAccess.rename_absolute(pending, target) != OK \
			or not _save_state({"bundled": {id: replacement}, "enabled": {id: new_consent}}):
		_recover_bundle_swap(id)
		return
	_icons.erase(id)
	_discard(backup)


## Before the atomic state write, the backup is authoritative; afterwards,
## the new fingerprint is. A stopped update is recovered before retrying.
func _recover_bundle_swap(id: String) -> bool:
	var pending := _root.path_join("bundle-next-" + id)
	var backup := _root.path_join("bundle-previous-" + id)
	var target := _folder(id)
	if DirAccess.dir_exists_absolute(backup):
		var installed := _bundle_fingerprint(target)
		var recorded: Variant = _state.get_value("bundled", id, false)
		if installed.is_empty() or not (recorded is String and recorded == installed):
			if DirAccess.dir_exists_absolute(target) and not _discard(target):
				return false
			if DirAccess.rename_absolute(backup, target) != OK:
				return false
		elif not _discard(backup):
			return false
	return not DirAccess.dir_exists_absolute(pending) or _discard(pending)


static func _bundle_fingerprint(folder: String, digest := "") -> String:
	var dir := DirAccess.open(folder)
	if dir == null or not dir.get_directories().is_empty():
		return ""
	var files := dir.get_files()
	for file: String in files:
		if dir.is_link(file):
			return ""
	var has_icon := files.has("icon.png")
	if files.size() != (3 if has_icon else 2) or not files.has("manifest.json") or not files.has("content.pck"):
		return ""
	var manifest := folder.path_join("manifest.json")
	var pack := folder.path_join("content.pck")
	var icon := folder.path_join("icon.png")
	var size := FileAccess.get_size(icon) if has_icon else 0
	if has_icon and (size < 24 or size > Package.MAX_ICON_BYTES):
		return ""
	if digest.is_empty():
		var a_size := FileAccess.get_size(manifest)
		var b_size := FileAccess.get_size(pack)
		if a_size < 1 or a_size > Manifest.MAX_BYTES or b_size < 1 or b_size > Package.MAX_PACK:
			return ""
		digest = FileAccess.get_sha256(manifest) + ":" + FileAccess.get_sha256(pack)
	if digest.length() != 129:
		return ""
	var icon_digest := FileAccess.get_sha256(icon) if has_icon else "none"
	return "" if icon_digest.is_empty() else digest + ":" + icon_digest


## Only the app supplies the stock reader. Published composition data is
## rebuilt on the main thread at boot or while the user is at the title.
func _configure_story_source(stock: Callable) -> void:
	_story_source = stock
	_rebuild_story()


func _story_state(campaign: String) -> Dictionary:
	return _story_results.get(campaign, {"ok": true, "active": false, "error": "", "conflicts": [], "operations": []})


func story_composition(_language: String) -> Dictionary:
	var native := _story_state("")
	var extra := ""
	if native.active and native.operations.any(func(op: Dictionary): return op.chapter == "append"):
		extra = Campaigns.COMPOSITION_EXTRA
	return {"ok": native.ok, "entry": Campaigns.COMPOSITION_ENTRY, "extra_entry": extra,
		"title": "Modded story", "error": native.error, "active": native.active}


func story_campaigns() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var native := story_composition("jp")
	if native.active or not native.ok or _story_state("").get("has_operations", false):
		rows.append({"id": Campaigns.COMPOSITION_ID, "title": native.title, "entry": "",
			"expanded_id": Campaigns.COMPOSITION_ID, "expanded_entry": native.entry if native.active else "",
			"ok": native.ok, "active": native.active, "error": native.error})
	for owner: String in _load_order:
		for entry: Dictionary in Campaigns.entries(owner):
			var id: String = entry.id
			var state := _story_state(id)
			var expanded := Campaigns.expanded_campaign_id(id)
			rows.append({"id": id, "title": entry.title, "entry": entry.entry, "expanded_id": expanded,
				"expanded_entry": expanded + "/" + entry.entry.get_file() if state.active else "",
				"ok": state.ok, "active": state.active, "error": state.error})
	var shown := {}
	for row: Dictionary in rows:
		shown[row.id] = true
	for id: String in _story_results:
		if id.is_empty() or shown.has(id) or not _story_results[id].get("has_operations", false):
			continue
		# An installed author may no longer register the campaign requested
		# by a dependency. Show why the expansion is unusable, not a dead play button.
		rows.append({"id": id, "title": id, "entry": "", "expanded_id": Campaigns.expanded_campaign_id(id),
			"expanded_entry": "", "ok": false, "active": false, "error": _story_results[id].error})
	rows.sort_custom(func(a: Dictionary, b: Dictionary): return a.id < b.id)
	return rows


func story_conflicts() -> Array:
	var rows := []
	var scopes := _story_results.keys()
	scopes.sort()
	for campaign: String in scopes:
		for conflict: Dictionary in _story_results[campaign].conflicts:
			var row := conflict.duplicate(true)
			row["campaign"] = campaign if not campaign.is_empty() else Campaigns.COMPOSITION_ID
			rows.append(row)
	return rows


func story_operations() -> Array:
	var rows := []
	for owner: String in _load_order:
		for operation: Dictionary in _entries[owner].api._story_operations.values():
			rows.append({"id": operation.id, "title": operation.title, "owner": owner,
				"campaign": operation.get("campaign", Campaigns.COMPOSITION_ID),
				"enabled": _state.get_value("story_disabled", operation.id, "") != Composition.signature(operation)})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	return rows


func resolve_story_conflict(id: String, fingerprint: String, decision: String) -> bool:
	for conflict: Dictionary in story_conflicts():
		if conflict.id != id or conflict.fingerprint != fingerprint:
			continue
		var value: Variant = null
		if not decision.is_empty():
			value = {"fingerprint": fingerprint, "decision": decision}
			if decision.begins_with("patch:"):
				var found := false
				for patch: Dictionary in conflict.compatibility:
					if patch.id == decision.trim_prefix("patch:"):
						value["patch_decision"] = patch.decision
						found = true
						break
				if not found:
					return false
			elif decision != "vanilla" and not conflict.candidates.any(func(candidate: Dictionary): return candidate.id == decision):
				return false
		return _change_story("" if conflict.campaign == Campaigns.COMPOSITION_ID else conflict.campaign, "story_resolutions", id, value)
	return false


func set_story_operation_enabled(id: String, enabled: bool) -> bool:
	if not Composition.operation_id(id):
		return false
	var owner := id.get_slice("/", 0)
	var local := id.get_slice("/", 1)
	if not _entries.has(owner) or not _entries[owner].api._story_operations.has(local):
		return false
	var operation: Dictionary = _entries[owner].api._story_operations[local]
	return _change_story(operation.get("campaign", ""), "story_disabled", id, null if enabled else Composition.signature(operation))


func _story_values(section: String) -> Dictionary:
	var values := {}
	if _state.has_section(section):
		for key: String in _state.get_section_keys(section):
			values[key] = _state.get_value(section, key)
	return values


func _collect_story() -> Dictionary:
	var operations := []
	var integrations := []
	for id: String in _load_order:
		var mod: Api = _entries[id].api
		var keys := mod._story_operations.keys()
		keys.sort()
		for key: String in keys:
			operations.append(mod._story_operations[key])
		integrations.append_array(mod._story_integrations.values())
	return {"operations": operations, "integrations": integrations}


func _evaluate_story(campaign: String, content: Dictionary, preferences: Dictionary, disabled: Dictionary) -> Dictionary:
	var scoped: Array = content.operations.filter(func(op: Dictionary): return op.get("campaign", "") == campaign)
	var result := Composition.resolve(scoped, content.integrations, preferences, disabled)
	result["has_operations"] = not scoped.is_empty()
	result["active"] = result.ok and not result.operations.is_empty()
	if result.active:
		var built := Campaigns.compile_composition(result.operations, result.revision, _story_source, _game_root, campaign)
		if built.ok:
			result["compiled"] = built.spec
		else:
			result.error = built.error
			result.ok = false
			result.active = false
	return result


func _rebuild_story() -> void:
	var content := _collect_story()
	var scopes := {"": true}
	for operation: Dictionary in content.operations:
		scopes[operation.get("campaign", "")] = true
	for previous: String in _story_results.keys():
		if not scopes.has(previous):
			Campaigns.clear_composition_scope(previous)
			_story_results.erase(previous)
	var order := scopes.keys()
	order.sort()
	for campaign: String in order:
		_rebuild_scope(campaign, content)


func _rebuild_scope(campaign: String, content: Dictionary) -> void:
	var state := _evaluate_story(campaign, content, _story_values("story_resolutions"), _story_values("story_disabled"))
	_publish_story_scope(campaign, state)


func _publish_story_scope(campaign: String, state: Dictionary) -> void:
	var compiled: Dictionary = state.get("compiled", {})
	state.erase("compiled")
	Campaigns.publish_composition_scope(campaign, compiled)
	_story_results[campaign] = state


func _change_story(campaign: String, section: String, id: String, value: Variant) -> bool:
	var preferences := _story_values("story_resolutions")
	var disabled := _story_values("story_disabled")
	var table := preferences if section == "story_resolutions" else disabled
	if value == null:
		table.erase(id)
	else:
		table[id] = value
	var content := _collect_story()
	var next := _evaluate_story(campaign, content, preferences, disabled)
	var awaiting_vote: bool = next.conflicts.any(func(row: Dictionary): return row.decision.is_empty())
	# A conflict or failed author in one campaign must not block another.
	if (not next.ok and not awaiting_vote) or not _set_state(section, id, value):
		return false
	# Publish only after preferences reach disk; a failed write never
	# exposes a transient campaign revision to the save-card workers.
	_publish_story_scope(campaign, next)
	return true


func create_settings_page(id: String) -> Control:
	if not _entries.has(id):
		return null
	var factory: Callable = _entries[id].api._settings_page
	if not factory.is_valid():
		return null
	var page := factory.call() as Control
	return page if is_instance_valid(page) and page.get_parent() == null else null

func config_pages() -> Array[Dictionary]:
	var pages: Array[Dictionary] = []
	for id: String in _load_order:
		var page: Dictionary = _entries[id].api._config_page
		if not page.is_empty():
			pages.append({"id": id, "caption": page.caption, "restore": page.restore})
	return pages


func create_config_page(id: String, language: String) -> Control:
	var active: Dictionary = _entries.get(id, {})
	if active.is_empty():
		return null
	var page: Dictionary = active.api._config_page
	if page.is_empty():
		return null
	var factory: Callable = page.factory
	var content: Variant = factory.call({"language": language, "host_restore": page.restore.is_valid()}) if factory.is_valid() else null
	return content if is_instance_valid(content) and content is Control and content.get_parent() == null else null


func has_feedback_listeners() -> bool:
	for id: String in _load_order:
		if _entries[id].api._feedback_listener.is_valid():
			return true
	return false


func deliver_feedback(event: Dictionary) -> void:
	for id: String in _load_order:
		var listener: Callable = _entries[id].api._feedback_listener
		if listener.is_valid():
			listener.call(event.duplicate(true))


func window_frame_style() -> Dictionary:
	var reader := surfaces.policy_reader("window/frame")
	var selected: Variant = reader.call() if reader.is_valid() else null
	return Api._resolve_frame_selection(selected, _frame_catalog) if selected is Dictionary else {}


func story_accessibility() -> Dictionary:
	var reader := surfaces.policy_reader("story/accessibility")
	var raw: Variant = reader.call() if reader.is_valid() else null
	if not raw is Dictionary:
		return {}
	var report := {}
	var scale: Variant = raw.get("text_scale")
	if (scale is float or scale is int) and is_finite(float(scale)):
		report["text_scale"] = clampf(float(scale), 1.0, 1.3)
	if raw.get("reading_palette") in ["original", "dark", "light"]:
		report["reading_palette"] = raw.reading_palette
	for key: String in ["reading_plate", "reduce_motion", "reduce_flashes"]:
		if raw.get(key) is bool:
			report[key] = raw[key]
	return report


func story_touch_policy() -> Dictionary:
	var read := surfaces.policy_reader("story/input")
	if not read.is_valid():
		return {}
	var policy: Variant = read.call()
	if not policy is Dictionary:
		return {}
	var result := {}
	if policy.get("panel_reveal") == "hold":
		result["panel_reveal"] = "hold"
		var ms: Variant = policy.get("hold_ms", 450)
		result["hold_ms"] = clampi(int(ms), 250, 1200) \
				if (ms is int or ms is float) and is_finite(float(ms)) else 450
	if policy.get("advance") == "dialogue_only":
		result["advance"] = "dialogue_only"
	if policy.get("touch_targets") == "roomy":
		result["touch_targets"] = "roomy"
	if policy.get("panel_size") == "large":
		result["panel_size"] = "large"
	return result


## Only successfully activated packages contribute entries. Never expose their factories to TITLE.
func title_actions() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: String in _load_order:
		for entry: Dictionary in _entries[id].api._title_actions.values():
			var descriptor := entry.duplicate()
			descriptor.erase("factory")
			rows.append(descriptor)
	return rows


func create_title_page(id: String) -> Control:
	var owner := id.get_slice("/", 0)
	var local_id := id.get_slice("/", 1)
	if not _entries.has(owner):
		return null
	var entry: Dictionary = _entries[owner].api._title_actions.get(local_id, {})
	if entry.get("id") != id:
		return null
	var factory: Callable = entry.factory
	if not factory.is_valid():
		return null
	var page := factory.call() as Control
	return page if is_instance_valid(page) and page.get_parent() == null else null


func has_settings(id: String) -> bool:
	return _entries.has(id) and _entries[id].api._settings_page.is_valid()

func has_active_mods() -> bool:
	return not _entries.is_empty()

## Main-thread observations only. Give every listener its own value copy.
func notify_story(kind: String, context: Dictionary) -> void:
	for active: Dictionary in _entries.values():
		active.api.story_event.emit(kind, context.duplicate(true))

func resolve_surface_conflict(id: String, decision: String) -> bool:
	var conflict := surfaces.conflict(id)
	if conflict.is_empty() or (decision not in ["", "vanilla"] and not conflict.options.has(decision)):
		return false
	return _set_state("surface_resolutions", id, decision if not decision.is_empty() else null)


func _surface_conflicts(id: String) -> Array:
	var result := []
	var seen := {}
	for row: Dictionary in surfaces.diagnostics(id):
		var key: String = row.conflict
		if key.is_empty() or seen.has(key):
			continue
		seen[key] = true
		var conflict := surfaces.conflict(key)
		conflict["next"] = _state.get_value("surface_resolutions", key, "")
		result.append(conflict)
	return result


func list_packages() -> Array:
	var found := _catalog()
	var rows := []
	for id: String in found:
		var status: Dictionary = found[id]
		rows.append({"id": id, "title": status.get("title", id), "version": status.get("version", ""),
			"description": status.get("description", ""), "author": status.get("author", ""), "icon": _icon(id),
			"load_position": _load_order.find(id) + 1, "order_reason": _ordering.get(id, {}).duplicate(true),
			"visual_overrides": _visual_diagnostics.get(id, []).duplicate(true),
			"surfaces": surfaces.diagnostics(id), "surface_conflicts": _surface_conflicts(id),
			"enabled": not str(_state.get_value("enabled", id, "")).is_empty(),
			"loaded": _entries.has(id), "has_settings": has_settings(id), "campaigns": Campaigns.entries(id) if _entries.has(id) else [], "issue": _issues.get(id, status.get("error", ""))})
	return rows

## The caller must present executable-code consent before calling with true.
## Pin consent to both the manifest and pack bytes, not just the mod ID.
func set_enabled(id: String, enabled: bool) -> bool:
	if not Manifest.valid_id(id) or not _can_store:
		return false
	var digest := ""
	if enabled:
		var manifest := _installed(id)
		if not manifest.ok:
			return false
		digest = _digest(id)
		if digest.is_empty():
			return false
		if _mounted.has(id):
			# A pack already mounted this boot cannot be replaced in place.
			if not _entries.has(id) or digest != _mounted[id]:
				return false
		elif not Package.inspect_pack(_pack(id), manifest, _claimed).ok:
			return false
	return _set_state("enabled", id, digest)

func remove_package(id: String) -> bool:
	if not Manifest.valid_id(id) or not _can_store or not _recover_bundle_swap(id) or _mounted.has(id) or not str(_state.get_value("enabled", id, "")).is_empty():
		return false
	# Mod-owned data lives outside packages/ and is never removed here.
	_icons.erase(id)
	return _discard(_folder(id))

func set_safe_mode(active: bool) -> bool:
	if not _set_state("startup", "safe_mode", active):
		return false
	if active:
		return true
	return not FileAccess.file_exists(_marker()) or DirAccess.remove_absolute(_marker()) == OK

func is_safe_mode() -> bool:
	return recovered or bool(_state.get_value("startup", "safe_mode", false))

func safe_mode_next_boot() -> bool:
	return bool(_state.get_value("startup", "safe_mode", false)) or ((recovered or _activation_failed) and FileAccess.file_exists(_marker()))

func locale_preference(domain: String, fallback: String) -> String:
	var value := Campaigns.Locales.normalize(str(_state.get_value("locales", domain, "")))
	return value if locales.supports(domain, value) else fallback

func set_locale_preference(domain: String, locale: String) -> bool:
	if domain not in ["ui", "story"]:
		return false
	var normalized := Campaigns.Locales.normalize(locale)
	if not locale.is_empty() and (normalized.is_empty() or not locales.supports(domain, normalized)):
		return false
	return _set_state("locales", domain, normalized)

func title_button_visible() -> bool:
	return bool(_state.get_value("interface", "show_title_button", true))

func set_title_button_visible(visible: bool) -> bool:
	return _set_state("interface", "show_title_button", visible)

func enter_safe_mode() -> bool:
	return set_safe_mode(true)

## Call once per process and never while evaluating a narrative preview.
func boot(force_safe_mode := false) -> bool:
	if _attempted:
		return false
	_attempted = true
	recovered = FileAccess.file_exists(_marker())
	if recovered:
		var pending := FileAccess.open(_marker(), FileAccess.READ)
		if pending != null and pending.get_length() <= 200:
			var previous := pending.get_line()
			if Manifest.valid_id(previous):
				_report_issue(previous, "The last startup stopped while loading this mod. Safe mode is active.")
	if not _can_store:
		for id: String in _catalog():
			_report_issue(id, "Could not read saved mod settings. No mods were loaded.")
	if force_safe_mode or is_safe_mode() or not _can_store:
		return true
	var accepted := _accepted_packages()
	var order := _activation_order(accepted)
	if order.is_empty():
		return true
	if DirAccess.make_dir_recursive_absolute(_root) != OK or not _write_marker(""):
		return false
	_starting = true
	for id in order:
		if not _write_marker(id) or not _activate(id, accepted[id]):
			_activation_failed = true
			if not _issues.has(id):
				_report_issue(id, "Could not safely prepare this mod for startup.")
			_rollback_boot(id)
			return false
		_load_order.append(id)
	if not _write_marker(""):
		_activation_failed = true
		_rollback_boot("")
		return false
	surfaces.seal(_load_order, _mounted, _state)
	_apply_interface_assets()
	_apply_visual_overrides()
	_rebuild_story()
	return true


func _accepted_packages() -> Dictionary:
	var catalog := _catalog()
	var accepted := {}
	for id: String in catalog:
		var expected := str(_state.get_value("enabled", id, ""))
		if expected.is_empty():
			continue
		if not catalog[id].ok:
			_issues[id] = catalog[id].error
		elif _digest(id) != expected:
			_issues[id] = "The installed mod changed. Disable it and review it before enabling again."
		else:
			accepted[id] = catalog[id]
	return accepted

func _activation_order(accepted: Dictionary) -> Array[String]:
	_flag_conflicts(accepted)
	var plan := preload("res://mods/mod_load_order.gd").resolve(accepted, _issues)
	_issues.merge(plan.issues, true)
	_ordering = plan.reasons
	return plan.order


func locale_font(locale: String, domain: String) -> Font:
	var tag := Campaigns.Locales.normalize(locale)
	var owner := locales.owner(tag)
	return _entries[owner].api._locale_fonts.get(tag + "/" + domain) if _entries.has(owner) else null


func has_localized_textures(locale: String) -> bool:
	locale = Campaigns.Locales.normalize(locale)
	var owner := locales.owner(locale)
	return _entries.has(owner) and _entries[owner].api._localized_textures.has(locale)


func preinstall_locale() -> Dictionary:
	if not _can_store or is_safe_mode() or FileAccess.file_exists(_marker()):
		return {}
	var record := InstallerLocale.load_record(_root.path_join("installer_locale.dat"))
	var owner: Variant = record.get("owner")
	var tag := str(_state.get_value("locales", "ui", ""))
	if tag.is_empty() or record.get("locale") != tag or not owner is String or not Manifest.valid_id(owner):
		return {}
	var approved := str(_state.get_value("enabled", owner, ""))
	if approved.is_empty() or record.get("digest") != approved \
			or not _activation_order(_accepted_packages()).has(owner):
		return {}
	var catalog := InstallerLocale.apply(record)
	return {"catalog": catalog, "locale": tag} if catalog != null else {}


func save_installer_locale() -> void:
	if not _can_store or is_safe_mode() or _activation_failed or FileAccess.file_exists(_marker()):
		return
	var locale := locale_preference("ui", "")
	var owner := locales.owner(locale)
	if not _entries.has(owner):
		return
	var digest := str(_mounted.get(owner, ""))
	if digest.is_empty():
		return
	var messages := locales.installer_strings(locale)
	var sheets: Dictionary = _entries[owner].api._installer_region_payloads(locale)
	if not messages.is_empty() or not sheets.is_empty():
		InstallerLocale.save_record(_root.path_join("installer_locale.dat"), {"version": 1,
			"locale": locale, "owner": owner, "digest": digest, "messages": messages, "sheets": sheets})


func _apply_interface_assets() -> void:
	var locale := locale_preference("ui", "")
	var owner := locales.owner(locale)
	if _entries.has(owner):
		var failed: int = _entries[owner].api._apply_ui_textures(locale)
		if failed > 0:
			_issues[owner] = "One or more localized interface textures could not be applied."

func _apply_visual_overrides() -> void:
	var targets := {}
	for slot in _load_order.size():
		var owner := _load_order[slot]
		var data: Api = _entries[owner].api
		for target: String in data._visual_overrides:
			var item: Dictionary = data._visual_overrides[target].duplicate()
			item["owner"] = owner
			item["position"] = slot
			targets.get_or_add(target, []).append(item)
	for target: String in targets:
		var candidates: Array = targets[target]
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.priority > b.priority if a.priority != b.priority else a.position < b.position)
		var winner := "locale_or_legacy" if Api.ImageSource.has_skin(target) else ""
		for item: Dictionary in candidates:
			var status := "shadowed"
			var data: Api = _entries[item.owner].api
			if winner.is_empty():
				if data._replace_path(target, item.relative):
					winner = item.owner
					status = "applied"
				else:
					status = "invalid"
			_visual_diagnostics.get_or_add(item.owner, []).append({"asset": item.asset,
				"priority": item.priority, "result": status, "winner": winner})


## Let the host call this after it is ready. A failed activation leaves the
## marker in place; the next launch is safe until the user explicitly retries.
func mark_boot_ready() -> bool:
	if not _starting:
		return not recovered
	if _activation_failed:
		return false
	if DirAccess.remove_absolute(_marker()) != OK:
		return false
	_starting = false
	save_installer_locale()
	return true

func _activate(id: String, manifest: Dictionary) -> bool:
	var check := Package.inspect_pack(_pack(id), manifest, _claimed)
	if not check.ok:
		_issues[id] = "Activation failed: " + check.error
		return false
	if not ProjectSettings.load_resource_pack(_pack(id), false):
		_issues[id] = "Activation failed: Godot did not mount the pack."
		return false
	_mounted[id] = _digest(id)
	for path: String in check.paths:
		_claimed[path] = id
	var entry := ResourceLoader.load(Manifest.CONTENT_ROOT + id + "/" + manifest.entry) as GDScript
	if entry == null or not entry.can_instantiate() or entry.get_instance_base_type() != &"RefCounted":
		_issues[id] = "Activation failed: the entry must extend RefCounted."
		return false
	var instance: Variant = entry.new()
	if instance == null or not instance.has_method("activate"):
		_issues[id] = "Activation failed: the entry has no activate(api) function."
		return false
	var services := {}
	for provider: String in manifest.dependencies:
		services[provider] = _entries[provider].api._services
	var font := _ui_font.call() as Font if _ui_font.is_valid() else null
	var api := Api.new(id, _game_root, services, _root.path_join("data"), font, _ui_sound, locales, manifest.version)
	for provider: String in manifest.dependencies:
		api._dependency_operations[provider] = _entries[provider].api._story_operations
	api._surfaces = weakref(surfaces)
	api._frame_catalog = _frame_catalog
	api._ui._help_settings = _ui_settings
	api._title_slots = maxi(0, TitleActions.MAX_ACTIONS - title_actions().size())
	var result: Variant = instance.activate(api)
	api._registration_open = false
	if not result is bool or not result:
		_rollback_owner(id)
		_issues[id] = "Activation failed: activate(api) did not return true."
		return false
	_entries[id] = {"entry": instance, "api": api}
	for local_id: String in api._frame_providers:
		var frame: Dictionary = api._frame_providers[local_id].duplicate()
		frame["owner"] = id
		_frame_catalog[id + "/" + local_id] = frame
	api._window_frame_changed.connect(window_frame_changed.emit)
	api._story_accessibility_changed.connect(story_accessibility_changed.emit)
	return true

## Only host-managed registrations roll back. A mounted PCK and any
## side effects of trusted third-party code cannot be undone by Godot.
func _rollback_owner(id: String) -> void:
	Campaigns.remove_owner(id)
	for path: String in Api.ImageSource.remove_skins(id):
		Api.Assets.invalidate_image(path)
		Api.Assets.invalidate_image(path.trim_prefix(_game_root + "/"))
	locales.remove_owner(id)

func _rollback_boot(failed: String) -> void:
	Campaigns.clear_composition()
	_story_results.clear()
	for id: String in _entries:
		_rollback_owner(id)
		var suffix := ": " + failed if not failed.is_empty() else "."
		_report_issue(id, "This session's mod startup was rolled back" + suffix)
	_entries.clear()
	_load_order.clear()
	surfaces = Surfaces.new()

func _write_marker(id: String) -> bool:
	# Replace atomically so a failed diagnostic write cannot erase the guard.
	var target := _marker()
	var temp := target + ".partial"
	var marker := FileAccess.open(temp, FileAccess.WRITE)
	if marker == null:
		return false
	marker.store_line(id)
	marker.flush()
	var written := marker.get_error() == OK
	marker.close()
	if not written or DirAccess.rename_absolute(temp, target) != OK:
		DirAccess.remove_absolute(temp)
		return false
	return true

func _flag_conflicts(accepted: Dictionary) -> void:
	# Symmetric in effect even when declared by only one author. A title,
	# ID or filesystem ordering never silently decides the winning mod.
	var conflicts := {}
	for id: String in accepted:
		for other: String in accepted[id].get("conflicts", []):
			if accepted.has(other):
				conflicts.get_or_add(id, {})[other] = true
				conflicts.get_or_add(other, {})[id] = true
	for id: String in conflicts:
		var others: Array = conflicts[id].keys()
		others.sort()
		_report_issue(id, "Conflicting enabled mods: " + ", ".join(others))

func _report_issue(id: String, message: String) -> void:
	_issues[id] = message

func _order(id: String, accepted: Dictionary, _visited: Dictionary, result: Array[String]) -> bool:
	var plan := _activation_order(accepted)
	if not plan.has(id):
		return false
	var required := {}
	var pending := [id]
	while not pending.is_empty():
		var key: String = pending.pop_back()
		if not required.has(key):
			required[key] = true
			pending.append_array(accepted[key].dependencies.keys())
	for key: String in plan:
		if required.has(key) and not result.has(key):
			result.append(key)
	return true

func _catalog() -> Dictionary:
	var directory := _root.path_join("packages")
	if not DirAccess.dir_exists_absolute(directory):
		return {}
	var folders := DirAccess.get_directories_at(directory)
	folders.sort()
	var found := {}
	for id: String in folders:
		if Manifest.valid_id(id):
			found[id] = _installed(id)
	return found

func _installed(id: String) -> Dictionary:
	var file := FileAccess.open(_folder(id).path_join("manifest.json"), FileAccess.READ)
	if file == null or file.get_length() > Manifest.MAX_BYTES:
		return Manifest.fail("The installed manifest is missing or invalid.")
	var data := Manifest.parse(file.get_as_text())
	if data.ok and data.id != id:
		return Manifest.fail("The installed mod ID does not match its folder.")
	return data

func _icon(id: String) -> Texture2D:
	if not _icons.has(id):
		var file := FileAccess.open(_folder(id).path_join("icon.png"), FileAccess.READ)
		var image := Package.icon_image(file.get_buffer(file.get_length())) \
			if file != null and file.get_length() <= Package.MAX_ICON_BYTES else null
		if image != null:
			var extent := image.get_size()
			var largest := maxi(extent.x, extent.y)
			if largest > 128:
				image.resize(maxi(1, extent.x * 128 / largest), maxi(1, extent.y * 128 / largest), Image.INTERPOLATE_LANCZOS)
		_icons[id] = ImageTexture.create_from_image(image) if image != null else null
	return _icons[id]

func _digest(id: String) -> String:
	var pack := _pack(id)
	var file := FileAccess.open(pack, FileAccess.READ)
	if file == null or file.get_length() > Package.MAX_PACK:
		return ""
	file.close()
	var a := FileAccess.get_sha256(_folder(id).path_join("manifest.json"))
	var b := FileAccess.get_sha256(pack)
	return a + ":" + b if not a.is_empty() and not b.is_empty() else ""

func _set_state(section: String, key: String, value: Variant) -> bool:
	return _save_state({section: {key: value}})


func _save_state(changes: Dictionary) -> bool:
	if not _can_store or DirAccess.make_dir_recursive_absolute(_root) != OK:
		return false
	var next := ConfigFile.new()
	for group: String in _state.get_sections():
		for field: String in _state.get_section_keys(group):
			next.set_value(group, field, _state.get_value(group, field))
	for section: String in changes:
		for key: String in changes[section]:
			next.set_value(section, key, changes[section][key])
	var destination := _root.path_join("state.cfg")
	var temp := destination + ".partial"
	if next.save(temp) != OK or DirAccess.rename_absolute(temp, destination) != OK:
		DirAccess.remove_absolute(temp)
		return false
	_state = next
	return true

func _folder(id: String) -> String:
	return _root.path_join("packages").path_join(id)

func _pack(id: String) -> String:
	return _folder(id).path_join("content.pck")

func _marker() -> String:
	return _root.path_join("boot.pending")

static func _discard(path: String) -> bool:
	for name in ["manifest.json", "content.pck", "icon.png"]:
		var file := path.path_join(name)
		if FileAccess.file_exists(file) and DirAccess.remove_absolute(file) != OK:
			return false
	return DirAccess.remove_absolute(path) == OK
