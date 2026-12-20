extends Control
## Presentation only. The host owns package contents, settings and restart policy.
signal import_requested
signal activation_requested(id: String, enabled: bool)
signal remove_requested(id: String)
signal diagnostics_requested(id: String)
signal composition_extra_requested
signal composition_requested
signal operation_requested(id: String, enabled: bool)
signal resolution_requested(id: String, fingerprint: String, decision: String)
signal campaign_requested(entry: String)
signal campaign_slot_requested(id: String, slot: int)
signal settings_requested(id: String)
signal locale_requested(domain: String, locale: String)
signal safe_mode_requested
signal title_button_visibility_requested(visible_on_title: bool)
signal back_requested
signal sound_requested(cue: String)

const Kit := preload("res://mods/ui/ui_kit.gd")
const Backdrop := preload("res://installation/ui/wave_backdrop.gd")

var _rows: Array = []
var _title_visible := true
var _safe_mode := false
var _font: Font
var _list: VBoxContainer
var _details: VBoxContainer
var _heading: Label
var _count: Label
var _settings: Kit.Pill
var _safe: Kit.Pill
var _selected := ""
var _dialog: ConfirmationDialog
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _active_tab := 0
var translate_mod_ui := Callable()
var initial_tab := 0
var _mod_locales := {}
var _mod_locale_selections := {}
var _locale_controls := VBoxContainer.new()
const NATIVE_CAMPAIGN := "aquarium.composition/default"
var _campaigns: Array = []
var _campaign_slots: Array = []
var _selected_campaign := NATIVE_CAMPAIGN
var _composition := {}
var _conflicts: Array = []
var _operations: Array = []
var _story_rows: VBoxContainer
var _diagnostic_rows: VBoxContainer

func configure(rows: Array, mods_button_visible: bool, menu_font: Font = null, safe_mode := false) -> void:
	_rows = rows.duplicate(true)
	_title_visible = mods_button_visible
	_safe_mode = safe_mode
	_font = menu_font
	if is_node_ready():
		theme = Kit.make_theme(_font)
		_refresh()

func _localized(key: String, fallback: String) -> String:
	return str(translate_mod_ui.call("aquarium.mod_menu." + key, fallback)) if translate_mod_ui.is_valid() else fallback

# Translate only diagnostics owned by the host. Package IDs and arbitrary
# author-provided diagnostics are data, not translation keys.
func _diagnostic(reason: String) -> String:
	if reason == "Review this saved decision: the operations or compatibility patch changed.":
		return _localized("stale_resolution", tr("Review this saved decision: the operations or compatibility patch changed."))
	match reason:
		"Incompatible story operations at the same point.":
			return _localized("conflict_same_point", tr("Incompatible story operations at the same point."))
		"Resolve the story conflicts before playing this composition.":
			return _localized("resolve_before_play", tr("Resolve the story conflicts before playing this composition."))
		"Story operation dependencies contain a cycle.":
			return _localized("operation_cycle", tr("Story operation dependencies contain a cycle."))
		"Too many active story operations.":
			return _localized("operation_limit", tr("Too many active story operations."))
	return reason

func configure_story(composition: Dictionary, conflicts: Array, operations: Array, campaigns: Array = [], slots: Array = []) -> void:
	_campaigns = campaigns.duplicate(true)
	_campaign_slots = slots.duplicate(true)
	_operations = operations.duplicate(true)
	_composition = composition.duplicate(true)
	_conflicts = conflicts.duplicate(true)
	if is_node_ready():
		_refresh_story()

func _refresh_story() -> void:
	var previous := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var restore_focus := previous != null and _story_rows.is_ancestor_of(previous)
	_clear(_story_rows)
	_story_rows.add_child(Kit.section(_localized("composition_heading", tr("Story composition"))))
	var current := _composition
	if _campaigns.is_empty(): _selected_campaign = NATIVE_CAMPAIGN
	var picker: OptionButton
	if not _campaigns.is_empty():
		picker = OptionButton.new()
		var selected_index := 0
		for index in _campaigns.size():
			var campaign: Dictionary = _campaigns[index]
			var title := str(campaign.title)
			if campaign.id == NATIVE_CAMPAIGN:
				title = _localized("original_campaign", tr("Original campaign"))
			picker.add_item(title)
			picker.set_item_metadata(index, campaign.id)
			if campaign.id == _selected_campaign:
				selected_index = index
		picker.select(selected_index)
		var selected: Dictionary = _campaigns[selected_index]
		_selected_campaign = selected.id
		if _selected_campaign != NATIVE_CAMPAIGN:
			current = selected
		picker.item_selected.connect(func(index: int):
			_selected_campaign = str(picker.get_item_metadata(index))
			_refresh_story()
			var new_picker := _story_rows.get_node_or_null("CampaignPicker") as OptionButton
			if new_picker: new_picker.grab_focus())
		picker.name = "CampaignPicker"
		_story_rows.add_child(picker)
		if restore_focus: picker.grab_focus()
	var error := str(current.get("error", ""))
	if not error.is_empty():
		_text(_story_rows, _diagnostic(error))
	if _selected_campaign == NATIVE_CAMPAIGN:
		if not current.get("active", false) and error.is_empty():
			_text(_story_rows, _localized("no_composition", tr("No changes to the original campaign are active.")))
		if current.get("active", false) or not current.get("ok", true) or not str(current.get("entry", "")).is_empty():
			var play := _button(_localized("play_composition", tr("Play modified story")), composition_requested.emit)
			play.disabled = not current.get("active", false) or not current.get("ok", false) or str(current.get("entry", "")).is_empty()
			_story_rows.add_child(play)
			if not str(current.get("extra_entry", "")).is_empty():
				var extra := _button(_localized("play_composition_extra", tr("Play modified EXTRA")), composition_extra_requested.emit)
				extra.disabled = play.disabled
				_story_rows.add_child(extra)
	else:
		var entry := str(current.get("entry", ""))
		if not entry.is_empty():
			_story_rows.add_child(_button(_localized("start_base_campaign", tr("Start base campaign")), campaign_requested.emit.bind(entry)))
		if current.get("active", false):
			var expanded := str(current.get("expanded_entry", ""))
			var launch := _button(_localized("start_expanded_campaign", tr("Start expanded campaign")), campaign_requested.emit.bind(expanded))
			launch.disabled = expanded.is_empty() or not current.get("ok", false)
			_story_rows.add_child(launch)
	_add_campaign_progress(current)
	for row: Dictionary in _conflicts:
		if row.get("campaign", NATIVE_CAMPAIGN) != _selected_campaign: continue
		_story_rows.add_child(Kit.heading(str(row.id), 30))
		_text(_story_rows, _diagnostic(str(row.reason)))
		var source := str(row.get("source", ""))
		var decision := str(row.get("decision", ""))
		if not source.is_empty():
			_text(_story_rows, "%s: %s" % [source, decision])
		for candidate: Dictionary in row.get("candidates", []):
			var caption := "%s · %s" % [candidate.title, candidate.owner]
			_resolution_button(row, str(candidate.id), caption)
		_resolution_button(row, "vanilla", _localized("keep_original", tr("Keep the original at this point")))
		for patch: Dictionary in row.get("compatibility", []):
			var patch_id := str(patch.id)
			var caption := _localized("use_compatibility", tr("Use compatibility patch: %s")).replace("%s", patch_id)
			_resolution_button(row, "patch:" + patch_id, caption)
		if row.get("stale", false) or not str(row.get("preference", "")).is_empty() or (not decision.is_empty() and source == "user"):
			_resolution_button(row, "", _localized("clear_decision", tr("Clear my choice")))

	if _operations.any(func(op: Dictionary): return op.get("campaign", NATIVE_CAMPAIGN) == _selected_campaign):
		_story_rows.add_child(Kit.section(_localized("operations", tr("Story operations"))))
	for op: Dictionary in _operations:
		if op.get("campaign", NATIVE_CAMPAIGN) != _selected_campaign: continue
		var on := bool(op.get("enabled", true))
		var action := _localized("disable_operation", tr("Disable %s")) if on else _localized("enable_operation", tr("Enable %s"))
		var caption := action.replace("%s", "%s · %s" % [op.title, op.owner])
		_story_rows.add_child(_button(caption, operation_requested.emit.bind(str(op.id), not on)))

func _add_campaign_progress(current: Dictionary) -> void:
	var items := _campaign_slots.filter(func(item: Dictionary):
		return item.id == _selected_campaign or item.id == current.get("expanded_id", ""))
	if items.is_empty(): return
	_story_rows.add_child(Kit.section(_localized("campaign_progress", tr("Campaign saves"))))
	var expanded_id := str(current.get("expanded_id", ""))
	if _selected_campaign == NATIVE_CAMPAIGN or expanded_id.is_empty() or expanded_id == _selected_campaign:
		_add_campaign_resume(items[0], _localized("continue_campaign", tr("Continue latest save")))
	else:
		var originals := items.filter(func(item: Dictionary): return item.id == _selected_campaign)
		var expanded := items.filter(func(item: Dictionary): return item.id == expanded_id)
		if not originals.is_empty():
			_add_campaign_resume(originals[0], _localized("continue_base_campaign", tr("Continue base campaign")))
		if not expanded.is_empty():
			_add_campaign_resume(expanded[0], _localized("continue_expanded_campaign", tr("Continue expanded campaign")))
	for item: Dictionary in items:
		var caption := _localized("load_campaign_slot", tr("Load %s")).replace("%s", str(item.label))
		if _selected_campaign != NATIVE_CAMPAIGN and item.id == current.get("expanded_id", ""):
			caption = _localized("expanded_save_slot", tr("%s (expanded campaign)")).replace("%s", caption)
		if not str(item.date).is_empty(): caption += " · " + str(item.date)
		var action := _button(caption, campaign_slot_requested.emit.bind(item.id, item.slot))
		action.disabled = not str(item.reason).is_empty()
		_story_rows.add_child(action)
		if action.disabled: _text(_story_rows, str(item.reason))

func _add_campaign_resume(latest: Dictionary, caption: String) -> void:
	var resume := _button(caption, campaign_slot_requested.emit.bind(latest.id, latest.slot))
	resume.disabled = not str(latest.reason).is_empty()
	_story_rows.add_child(resume)


func _resolution_button(row: Dictionary, decision: String, caption: String) -> void:
	var action := _button(caption, resolution_requested.emit.bind(str(row.id), str(row.fingerprint), decision))
	action.disabled = str(row.get("decision", "")) == decision and not decision.is_empty()
	_story_rows.add_child(action)

func configure_locales(choices: Dictionary, selected: Dictionary) -> void:
	_mod_locales = choices
	_mod_locale_selections = selected
	if is_node_ready():
		_refresh_locales()

func _refresh_locales() -> void:
	_clear(_locale_controls)
	for domain: String in ["ui", "story"]:
		var entries: Array = _mod_locales.get(domain, [])
		if entries.is_empty():
			continue
		var field := OptionButton.new()
		_text(_locale_controls, _localized("interface_language", tr("Mod interface language")) if domain == "ui" else _localized("story_language", tr("Mod campaign language")))
		field.add_item(_localized("source_language", tr("Use original text")))
		field.set_item_metadata(0, "")
		for entry in entries:
			var index := field.item_count
			field.add_item(entry.name)
			field.set_item_metadata(index, entry.locale)
			if entry.locale == _mod_locale_selections.get(domain):
				field.select(index)
		field.item_selected.connect(func(index: int): locale_requested.emit(domain, str(field.get_item_metadata(index))))
		_locale_controls.add_child(field)

func _button(caption: String, action: Callable, footer := false) -> Kit.Pill:
	return Kit.pill(caption, action, sound_requested.emit, footer)

func _text(parent: Control, caption: String, size := 26) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	parent.add_child(label)
	return label

func _ready() -> void:
	theme = Kit.make_theme(_font)
	var bg := Backdrop.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# CONFIG-style pink/blue pairing on the shared INSTALL MENU wave shader.
	(bg.material as ShaderMaterial).set_shader_parameter("band_a", Color("#b5e1f5"))
	(bg.material as ShaderMaterial).set_shader_parameter("band_b", Color("#f6b8d1"))
	var header := Kit.title(_localized("title", tr("MOD MENU")))
	add_child(header)
	header.position = Vector2(44, 20)
	var tabs := HBoxContainer.new()
	tabs.position = Vector2(44 + header.get_combined_minimum_size().x + 24, 25)
	tabs.add_theme_constant_override("separation", 10)
	add_child(tabs)
	for label: String in [_localized("installed", tr("INSTALLED")), _localized("diagnostics", tr("DIAGNOSTICS")), _localized("settings", tr("SETTINGS")), _localized("story_tab", tr("STORY"))]:
		var tab := Kit.tab(label, _open_tab.bind(_tab_buttons.size()), sound_requested.emit)
		tabs.add_child(tab)
		_tab_buttons.append(tab)
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = 94
	panel.offset_bottom = -64
	panel.add_theme_stylebox_override("panel", Kit.plate(Color.WHITE, 21))
	var outer := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(outer)
	var pages := VBoxContainer.new()
	outer.add_child(pages)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.add_child(columns)
	_pages.append(columns)
	columns.add_theme_constant_override("separation", 54)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(left)
	left.add_child(Kit.section(_localized("installed_heading", tr("Installed mods"))))
	_count = _text(left, "")
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	var details_scroll := ScrollContainer.new()
	details_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_scroll.follow_focus = true
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(details_scroll)
	_details = VBoxContainer.new()
	_details.add_theme_constant_override("separation", 20)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_scroll.add_child(_details)
	var diagnostics := ScrollContainer.new()
	diagnostics.follow_focus = true
	diagnostics.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.add_child(diagnostics)
	_pages.append(diagnostics)
	_diagnostic_rows = VBoxContainer.new()
	_diagnostic_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagnostic_rows.add_theme_constant_override("separation", 18)
	diagnostics.add_child(_diagnostic_rows)

	var settings_page := HBoxContainer.new()
	settings_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_page.add_theme_constant_override("separation", 54)
	pages.add_child(settings_page)
	_pages.append(settings_page)
	var settings := VBoxContainer.new()
	var recovery := VBoxContainer.new()
	for column in [settings, recovery]:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 20)
		settings_page.add_child(column)
	settings.add_child(Kit.section(_localized("title_screen", tr("Title screen"))))
	_text(settings, _localized("title_visibility_hint", tr("Hide or show the MOD entry without changing which packages are active.")))
	_settings = _button("", func(): title_button_visibility_requested.emit(not _title_visible))
	settings.add_child(_settings)
	recovery.add_child(Kit.section(_localized("startup_recovery", tr("Startup recovery"))))
	_text(recovery, _localized("safe_mode_hint", tr("Safe mode starts without mods on the next launch and keeps your installed packages.")))
	_safe = _button("", func() -> void:
		var message := tr("Allow enabled mods again on the next start?") if _safe_mode \
			else tr("Start next time without mods? Your installed packages will be kept.")
		_confirm(message, safe_mode_requested.emit))
	recovery.add_child(_safe)

	var story_scroll := ScrollContainer.new()
	story_scroll.follow_focus = true
	story_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.add_child(story_scroll)
	_pages.append(story_scroll)
	_story_rows = VBoxContainer.new()
	_story_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_story_rows.add_theme_constant_override("separation", 18)
	story_scroll.add_child(_story_rows)
	_refresh_story()

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	footer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	footer.offset_right = -24
	footer.offset_bottom = 0
	footer.add_child(Kit.tab(_localized("import", tr("IMPORT")), import_requested.emit, sound_requested.emit, false, true))
	footer.add_child(Kit.tab(_localized("back", tr("BACK")), back_requested.emit, sound_requested.emit, false, true))
	_dialog = Kit.confirmation(_localized("title", tr("MOD MENU")), "", _font)
	add_child(_dialog)
	_refresh()
	_pages[2].add_child(_locale_controls)
	_refresh_locales()
	_open_tab(clampi(initial_tab, 0, _tab_buttons.size() - 1))

func _open_tab(index: int) -> void:
	_active_tab = index
	for i in _pages.size():
		_pages[i].visible = i == index
		Kit.set_tab_selected(_tab_buttons[i], i == index)
	_tab_buttons[index].grab_focus()


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _refresh() -> void:
	_clear(_list)
	_count.text = _localized("package_count", tr("Packages: %d")).replace("%d", str(_rows.size()))
	_settings.text = _localized("hide_title", tr("Hide MOD on title")) if _title_visible else _localized("show_title", tr("Show MOD on title"))
	_safe.text = _localized("disable_safe_mode", tr("Allow mods next start")) if _safe_mode else _localized("enable_safe_mode", tr("Safe mode"))
	var selected: Dictionary = {}
	for row: Dictionary in _rows:
		var id := str(row.get("id", ""))
		if id == _selected: selected = row
		var btn := Kit.button(str(row.get("title", id)), _show.bind(row), sound_requested.emit)
		btn.set_meta(&"mod_id", id)
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_list.add_child(btn)
	if selected.is_empty() and not _rows.is_empty(): selected = _rows[0]
	_show(selected)
	_refresh_diagnostics()

func _refresh_diagnostics() -> void:
	_clear(_diagnostic_rows)
	_diagnostic_rows.add_child(Kit.section(_localized("diagnostics_heading", tr("Package diagnostics"))))
	if _rows.is_empty():
		_text(_diagnostic_rows, _localized("no_packages", tr("There are no installed packages to inspect.")))
	for row: Dictionary in _rows:
		var id := str(row.get("id", ""))
		var issue := str(row.get("issue", ""))
		var title := str(row.get("title", id))
		_diagnostic_rows.add_child(Kit.heading(title, 30))
		_text(_diagnostic_rows, issue if not issue.is_empty() else _localized("no_issue", tr("No issue reported for this package.")))
		_diagnostic_rows.add_child(_button(_localized("inspect", tr("Inspect package…")), diagnostics_requested.emit.bind(id)))

func _show(row: Dictionary) -> void:
	_clear(_details)
	_selected = str(row.get("id", ""))
	for btn: Button in _list.get_children():
		btn.theme_type_variation = &"SelectedModButton" if btn.get_meta(&"mod_id") == _selected else &""
	if row.is_empty():
		_details.add_child(Kit.section(_localized("package_details", tr("Package details"))))
		_text(_details, _localized("import_hint", tr("Import a local package to see its details here. Importing does not activate it.")))
		return
	var id := _selected
	var enabled := bool(row.get("enabled", false))
	_details.add_child(Kit.section(_localized("package_details", tr("Package details"))))
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 22)
	_details.add_child(identity)
	var tile := PanelContainer.new()
	tile.custom_minimum_size = Vector2(94, 94)
	tile.add_theme_stylebox_override("panel", Kit.plate(Kit.BLUSH, 16))
	identity.add_child(tile)
	var icon: Texture2D = row.get("icon")
	if icon:
		var image := TextureRect.new()
		image.texture = icon
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(image)
	else:
		var mark := Kit.heading(_localized("package_placeholder", "MOD"), 24)
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(mark)
	_heading = Kit.heading(str(row.get("title", id)))
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_child(_heading)
	_text(_details, "%s  ·  %s" % [id, str(row.get("version", ""))], 23)
	var author := str(row.get("author", ""))
	if not author.is_empty():
		_text(_details, author)
	var position := int(row.get("load_position", 0))
	if position > 0:
		_text(_details, _localized("load_order", tr("Load order: %d")).replace("%d", str(position)))
	var order: Dictionary = row.get("order_reason", {})
	if not order.is_empty():
		var priority := int(order.get("priority", 0))
		_text(_details, _localized("order_priority", tr("Priority: %d")).replace("%d", str(priority)))
		var needs: Array = order.get("requires", [])
		var before: Array = order.get("load_before", [])
		var after: Array = order.get("load_after", [])
		if not needs.is_empty():
			_text(_details, _localized("order_requires", tr("Requires: %s")).replace("%s", ", ".join(needs)))
		if not before.is_empty():
			_text(_details, _localized("order_before", tr("Load before: %s")).replace("%s", ", ".join(before)))
		if not after.is_empty():
			_text(_details, _localized("order_after", tr("Load after: %s")).replace("%s", ", ".join(after)))
	for replacement: Dictionary in row.get("visual_overrides", []):
		var detail := _localized("visual_applied", tr("Visual replacement applied: %s"))
		if replacement.result == "shadowed":
			detail = _localized("visual_shadowed", tr("Higher priority replacement used: %s"))
		elif replacement.result == "invalid":
			detail = _localized("visual_invalid", tr("Couldn't apply visual replacement: %s"))
		_text(_details, detail.replace("%s", str(replacement.asset)))
	_text(_details, str(row.get("description", "")))
	_text(_details, _localized("session_active", tr("Current session: active")) if row.get("loaded", false) else _localized("session_inactive", tr("Current session: inactive")))
	_text(_details, _localized("next_enabled", tr("Next start: enabled")) if enabled else _localized("next_disabled", tr("Next start: disabled")))
	var issue := str(row.get("issue", ""))
	if not issue.is_empty(): _text(_details, issue)
	var toggle := _button(_localized("disable", tr("Disable on next start")) if enabled else _localized("enable", tr("Enable on next start")), func():
		if enabled: activation_requested.emit(id, false)
		else: _confirm(tr("Enable this mod on next start? Its code runs with the game's permissions. Only enable mods from sources you trust."), activation_requested.emit.bind(id, true)))
	if row.get("has_settings", false):
		_details.add_child(_button(_localized("package_settings", tr("Mod settings…")), settings_requested.emit.bind(id)))
	for campaign: Dictionary in row.get("campaigns", []):
		_details.add_child(_button(_localized("play_campaign", tr("Play %s")).replace("%s", str(campaign.title)), campaign_requested.emit.bind(campaign.entry)))
	_details.add_child(toggle)
	_details.add_child(_button(_localized("remove_package", tr("Remove package…")), func(): _confirm(tr("Remove this package? Saves that require it may not load."), remove_requested.emit.bind(id))))

var _pending: Callable

func _confirm(message: String, action: Callable) -> void:
	if _dialog.visible: return
	_pending = action
	_dialog.dialog_text = message
	if not _dialog.confirmed.is_connected(_accept): _dialog.confirmed.connect(_accept)
	_dialog.popup_centered()

func _accept() -> void:
	var action := _pending
	_pending = Callable()
	if action.is_valid(): action.call()

func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and not _dialog.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back_requested.emit()
