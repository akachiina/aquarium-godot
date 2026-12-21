extends Control
## Presentation only. The host owns package contents, settings and restart policy.
signal import_requested
signal activation_requested(id: String, enabled: bool)
signal remove_requested(id: String)
signal diagnostics_requested(id: String)
signal surface_resolution_requested(fingerprint: String, decision: String)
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

const Help := preload("res://mods/ui/mod_help.gd")
const ModUi := preload("res://mods/ui/mod_ui.gd")
const Kit := preload("res://mods/ui/ui_kit.gd")
const PlateControl := preload("res://mods/ui/ui_plate_control.gd")
const Assets := preload("res://presentation/game_assets.gd")
const InstallerArt := preload("res://installation/ui/installer_art.gd")
const CONFIG_TITLED_AREA := Rect2(28, 19, 194, 66)
const CONFIG_TILE_OFFSET := Vector2(220, 0)
# CONFIG title ink begins at (45, 33); the live font has its own leading.
const TITLE_ORIGIN := Vector2(43, 21)
const Backdrop := preload("res://installation/ui/wave_backdrop.gd")

var _rows: Array = []
var _title_visible := true
var _safe_mode := false
var _font: Font
var _package_name_font: FontVariation
var _list: VBoxContainer
var _details: VBoxContainer
var _heading: Label
var _count: Label
var _title_options: Array[Button] = []
var _safe_options: Array[Button] = []
var _safe_badge: Button
var _selected := ""
var _dialog: ConfirmationDialog
var _dialog_title: Label
var _dialog_body: Label
var _dialog_scrim: ColorRect
var _dialog_copy: VBoxContainer
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _tab_indices: Array[int] = []
var _tabs: HBoxContainer
var _import: Button
var _mod_subpage := ""
var _list_filter := 0
var _mods_page: VBoxContainer
var _mods_notice: PanelContainer
var _mods_notice_row: HBoxContainer
var _mods_filters: HBoxContainer
var _empty_page: Control
var _active_tab := 0
var translate_mod_ui := Callable()
var initial_tab := 0
var help_settings: Help.Settings
var _help_chip: Variant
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
var _campaign_list: VBoxContainer
var _diagnostic_rows: VBoxContainer
var _diagnostic_actions: HBoxContainer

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
		if _tab_indices.has(3) != _has_story():
			_build_tabs()
			_open_tab(_active_tab)
		_refresh_story()

func _refresh_story() -> void:
	var previous := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var restore_focus := previous != null and _campaign_list.is_ancestor_of(previous)
	_clear(_story_rows)
	_clear(_campaign_list)
	var campaigns := _campaigns
	if campaigns.is_empty():
		campaigns = [{"id": NATIVE_CAMPAIGN, "title": _localized("original_campaign", tr("Original story"))}]
	var current := _composition
	var selected: Dictionary = campaigns[0]
	for campaign: Dictionary in campaigns:
		if campaign.id == _selected_campaign:
			selected = campaign
			break
	_selected_campaign = selected.id
	if _selected_campaign != NATIVE_CAMPAIGN:
		current = selected
	_campaign_list.add_child(Kit.section(_localized("composition_heading", tr("Campaigns"))))
	for campaign: Dictionary in campaigns:
		var title := _localized("original_campaign", tr("Original story")) if campaign.id == NATIVE_CAMPAIGN else str(campaign.title)
		var button := _menu_action(title, func():
			_selected_campaign = campaign.id
			_refresh_story(), true)
		button.custom_minimum_size.y = 58
		button.set_meta(&"campaign_id", campaign.id)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_campaign_list.add_child(button)
		if campaign.id == _selected_campaign:
			button.add_theme_stylebox_override("normal", Kit.plate(Color("#55B5E8"), 29))
			if restore_focus:
				button.grab_focus.call_deferred()
	var name := _localized("original_campaign", tr("Original story")) if _selected_campaign == NATIVE_CAMPAIGN else str(selected.title)
	_story_rows.add_child(Kit.section(name))

	var error := str(current.get("error", ""))
	if not error.is_empty():
		_text(_story_rows, _diagnostic(error))
	var launches := HFlowContainer.new()
	launches.add_theme_constant_override("h_separation", 16)
	_story_rows.add_child(launches)
	if _selected_campaign == NATIVE_CAMPAIGN:
		if not current.get("active", false) and error.is_empty():
			_text(_story_rows, _localized("no_composition", tr("No changes to the original campaign are active.")))
		if current.get("active", false) or not current.get("ok", true) or not str(current.get("entry", "")).is_empty():
			var play := _menu_action(_localized("play_composition", tr("Play with story mods")), composition_requested.emit, true)
			play.disabled = not current.get("active", false) or not current.get("ok", false) or str(current.get("entry", "")).is_empty()
			launches.add_child(play)
			if not str(current.get("extra_entry", "")).is_empty():
				var extra := _menu_action(_localized("play_composition_extra", tr("Play EXTRA with story mods")), composition_extra_requested.emit)
				extra.disabled = play.disabled
				launches.add_child(extra)
	else:
		var entry := str(current.get("entry", ""))
		if not entry.is_empty():
			launches.add_child(_menu_action(_localized("start_base_campaign", tr("Start base campaign")), campaign_requested.emit.bind(entry), true))
		if current.get("active", false):
			var expanded := str(current.get("expanded_entry", ""))
			var launch := _menu_action(_localized("start_expanded_campaign", tr("Start expanded campaign")), campaign_requested.emit.bind(expanded))
			launch.disabled = expanded.is_empty() or not current.get("ok", false)
			launches.add_child(launch)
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
		_story_rows.add_child(_bounded_action(caption, operation_requested.emit.bind(str(op.id), not on)))

func _add_campaign_progress(current: Dictionary) -> void:
	var items := _campaign_slots.filter(func(item: Dictionary):
		return item.id == _selected_campaign or item.id == current.get("expanded_id", ""))
	if items.is_empty(): return
	_story_rows.add_child(Kit.section(_localized("campaign_progress", tr("Saves"))))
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
		var slot_row := HBoxContainer.new()
		slot_row.add_theme_constant_override("separation", 20)
		_story_rows.add_child(slot_row)
		var slot_caption := str(item.label)
		if _selected_campaign != NATIVE_CAMPAIGN and item.id == expanded_id:
			slot_caption = _localized("expanded_save_slot", tr("%s (expanded campaign)")).replace("%s", slot_caption)
		var title := _text(slot_row, slot_caption, 24)
		title.custom_minimum_size.x = 160
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var date := _text(slot_row, str(item.date), 20)
		date.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		date.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var action := _menu_action(_localized("load_save_action", tr("Load")), campaign_slot_requested.emit.bind(item.id, item.slot), false, true)
		action.accessibility_name = caption
		action.disabled = not str(item.reason).is_empty()
		slot_row.add_child(action)
		if action.disabled: _text(_story_rows, str(item.reason))

func _add_campaign_resume(latest: Dictionary, caption: String) -> void:
	var resume := _menu_action(caption, campaign_slot_requested.emit.bind(latest.id, latest.slot), false, true)
	resume.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	resume.disabled = not str(latest.reason).is_empty()
	_story_rows.add_child(resume)


func _resolution_button(row: Dictionary, decision: String, caption: String) -> void:
	var action := _bounded_action(caption, resolution_requested.emit.bind(str(row.id), str(row.fingerprint), decision))
	action.disabled = str(row.get("decision", "")) == decision and not decision.is_empty()
	_story_rows.add_child(action)

func configure_locales(choices: Dictionary, selected: Dictionary) -> void:
	_mod_locales = choices
	_mod_locale_selections = selected
	if is_node_ready():
		_refresh_locales()

func _settings_heading(column: VBoxContainer, caption: String) -> void:
	var heading := Kit.section(caption)
	var title_row := heading.get_child(0) as Control
	title_row.custom_minimum_size.x = 0
	column.add_child(heading)


func _settings_row(column: VBoxContainer, caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size.y = 42
	column.add_child(row)
	var label := _text(row, caption, 23)
	label.custom_minimum_size.x = 318
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return row


func _settings_option(row: HBoxContainer, caption: String, action: Callable) -> Button:
	var control := PlateControl.new()
	control.setup("option", caption, action, sound_requested.emit, false,
		{"width": 207, "idle_ink": Color("#C4C4C4")})
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	return control


func _settings_space(column: VBoxContainer, pixels: float) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.custom_minimum_size.y = pixels
	column.add_child(space)


func _refresh_locales() -> void:
	_clear(_locale_controls)
	_settings_heading(_locale_controls, _localized("mod_languages", tr("Mod languages")))
	for domain: String in ["ui", "story"]:
		var entries: Array = _mod_locales.get(domain, [])
		var row := _settings_row(_locale_controls, _localized("interface_language", tr("Menus")) if domain == "ui" else _localized("story_language", tr("Story")))
		var field := OptionButton.new()
		Kit.PlateGlow.attach(field)
		field.custom_minimum_size = Vector2(420, 42)
		field.clip_text = true
		field.add_item(_localized("source_language", tr("As written by the author")))
		field.set_item_metadata(0, "")
		for entry in entries:
			var index := field.item_count
			field.add_item(entry.name)
			field.set_item_metadata(index, entry.locale)
			if entry.locale == _mod_locale_selections.get(domain):
				field.select(index)
		if entries.is_empty():
			field.select(0)
		field.item_selected.connect(func(index: int): locale_requested.emit(domain, str(field.get_item_metadata(index))))
		row.add_child(field)
		_bind_help(field, _localized("help_menu_language", tr("Choose a language for the game’s menus.")) if domain == "ui"
			else _localized("help_story_language", tr("Choose a language for the story.")))
	_settings_space(_locale_controls, 24)
	_settings_heading(_locale_controls, _localized("last_start_heading", tr("Last start")))
	var affected := _rows.filter(func(row: Dictionary) -> bool: return not str(row.get("issue", "")).is_empty()).size()
	var report := _localized("startup_ok", tr("All mods loaded normally."))
	if _safe_mode:
		report = _localized("safe_mode_banner", tr("Safe mode: mods will not load on the next start. Your mods and settings are kept."))
	elif affected > 0:
		report = _localized("startup_attention", tr("%d mods need your attention.")).replace("%d", str(affected))
	_text(_locale_controls, report, 23)
	var report_button := _menu_action(_localized("technical_report", tr("Technical report…")), _open_startup_report)
	report_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_locale_controls.add_child(report_button)
	_bind_help(report_button, _localized("help_report", tr("View mod startup and compatibility details.")))


func _request_safe_mode(enabled: bool) -> void:
	if enabled == _safe_mode:
		return
	var question := _localized("safe_off_question", tr("Load mods again?")) if _safe_mode \
		else _localized("safe_on_question", tr("Start without mods next time?"))
	var body := _localized("safe_off_body", tr("Mods that are ON load on the next start.")) if _safe_mode \
		else _localized("safe_on_body", tr("The game starts without mods until you turn them back on. Nothing is deleted."))
	_confirm(question, safe_mode_requested.emit, body)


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
	_help_chip = Help.for_surface(self, _font, help_settings)
	var installed := Assets.ui_image(Assets.PATHS["config.background"])
	if installed != null and installed.get_size() == Vector2(1920, 1080):
		var bg := TextureRect.new()
		bg.texture = installed
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# CONFIG is baked into the installed sheet. Sample a clean repeat of the
		# same pink/dot pattern before drawing the live MOD MENU title.
		var clean := AtlasTexture.new()
		clean.atlas = installed
		clean.region = Rect2(CONFIG_TITLED_AREA.position + CONFIG_TILE_OFFSET, CONFIG_TITLED_AREA.size)
		clean.filter_clip = true
		var title_backdrop := TextureRect.new()
		title_backdrop.name = "TitleBackdrop"
		title_backdrop.texture = clean
		title_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		title_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(title_backdrop)
		title_backdrop.anchor_left = CONFIG_TITLED_AREA.position.x / 1920.0
		title_backdrop.anchor_right = CONFIG_TITLED_AREA.end.x / 1920.0
		title_backdrop.anchor_top = CONFIG_TITLED_AREA.position.y / 1080.0
		title_backdrop.anchor_bottom = CONFIG_TITLED_AREA.end.y / 1080.0
	else:
		var bg := Backdrop.new()
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# Keep the procedural fallback when the player's CONFIG art is absent.
		(bg.material as ShaderMaterial).set_shader_parameter("band_a", Color("#b5e1f5"))
		(bg.material as ShaderMaterial).set_shader_parameter("band_b", Color("#f6b8d1"))
	var header := Kit.title(_localized("title", tr("MOD MENU")))
	add_child(header)
	header.position = TITLE_ORIGIN
	_tabs = HBoxContainer.new()
	_tabs.position = Vector2(TITLE_ORIGIN.x + header.get_combined_minimum_size().x + 32, 26)
	_tabs.add_theme_constant_override("separation", 11)
	add_child(_tabs)
	_build_tabs()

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
	var mods_inset := MarginContainer.new()
	mods_inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mods_inset.add_theme_constant_override("margin_left", 2)
	mods_inset.add_theme_constant_override("margin_right", 2)
	mods_inset.add_theme_constant_override("margin_top", 4)
	pages.add_child(mods_inset)
	_pages.append(mods_inset)
	_mods_page = VBoxContainer.new()
	_mods_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mods_page.add_theme_constant_override("separation", 24)
	mods_inset.add_child(_mods_page)
	_mods_notice = PanelContainer.new()
	_mods_notice.custom_minimum_size.y = 64
	_mods_notice.add_theme_stylebox_override("panel", Kit.plate(Kit.BLUSH, 32))
	_mods_page.add_child(_mods_notice)
	_mods_notice_row = HBoxContainer.new()
	_mods_notice_row.add_theme_constant_override("separation", 16)
	_mods_notice.add_child(_mods_notice_row)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mods_page.add_child(columns)
	columns.add_theme_constant_override("separation", 64)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.custom_minimum_size.x = 700
	columns.add_child(left)
	var installed_heading := Kit.section(_localized("installed_heading", tr("Installed")))
	left.add_child(installed_heading)
	var heading_row := installed_heading.get_child(0) as HBoxContainer
	var heading_space := Control.new()
	heading_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_row.add_child(heading_space)
	_count = _text(heading_row, "", 24)
	_count.autowrap_mode = TextServer.AUTOWRAP_OFF
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count.add_theme_color_override("font_color", Kit.LABEL_PINK)
	_count.add_theme_font_override("font", Kit.UiType.font("heading"))
	_mods_filters = HBoxContainer.new()
	_mods_filters.add_theme_constant_override("separation", 6)
	left.add_child(_mods_filters)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list_inset := MarginContainer.new()
	list_inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_inset.add_theme_constant_override("margin_left", 4)
	list_inset.add_theme_constant_override("margin_top", 4)
	left.add_child(list_inset)
	list_inset.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 9)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_list)
	_empty_page = HBoxContainer.new()
	_empty_page.add_theme_constant_override("separation", 28)
	_empty_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.add_child(_empty_page)
	_empty_page.add_child(_package_tile({}, 200, "NO DATA"))
	var empty_steps := VBoxContainer.new()
	empty_steps.add_theme_constant_override("separation", 12)
	empty_steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_page.add_child(empty_steps)
	empty_steps.add_child(Kit.section(_localized("empty_title", tr("No mods installed yet"))))
	for step: String in [
		_localized("empty_step_package", tr("1. Get a mod package (.zip) from someone you trust.")),
		_localized("empty_step_import", tr("2. Choose IMPORT and pick the file.")),
		_localized("empty_step_activate", tr("3. Turn the mod ON and restart the game.")),
	]:
		_text(empty_steps, step)
	var empty_import := _menu_action(_localized("empty_import", tr("IMPORT A MOD")), import_requested.emit, true)
	empty_steps.add_child(empty_import)
	_bind_help(empty_import, _localized("help_import", tr("Choose a mod ZIP to install.")))
	var details_scroll := ScrollContainer.new()
	details_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_scroll.follow_focus = true
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(details_scroll)
	_details = VBoxContainer.new()
	_details.add_theme_constant_override("separation", 20)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_scroll.add_child(_details)
	var diagnostics_page := VBoxContainer.new()
	diagnostics_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diagnostics_page.add_theme_constant_override("separation", 18)
	pages.add_child(diagnostics_page)
	_pages.append(diagnostics_page)
	var diagnostics := ScrollContainer.new()
	diagnostics.follow_focus = true
	diagnostics.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	diagnostics.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diagnostics_page.add_child(diagnostics)
	_diagnostic_rows = VBoxContainer.new()
	_diagnostic_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagnostic_rows.add_theme_constant_override("separation", 18)
	diagnostics.add_child(_diagnostic_rows)
	_diagnostic_actions = HBoxContainer.new()
	diagnostics_page.add_child(_diagnostic_actions)

	var settings_page := HBoxContainer.new()
	settings_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_page.add_theme_constant_override("separation", 72)
	pages.add_child(settings_page)
	_pages.append(settings_page)
	var settings := VBoxContainer.new()
	for column in [settings, _locale_controls]:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 16)
		settings_page.add_child(column)
	_settings_heading(settings, _localized("title_screen", tr("Title screen")))
	var visibility := _settings_row(settings, _localized("mod_entry_caption", tr("MOD on the title screen")))
	_title_options.append(_settings_option(visibility, _localized("show_title", tr("Show")), func():
		if not _title_visible: title_button_visibility_requested.emit(true)))
	_title_options.append(_settings_option(visibility, _localized("hide_title", tr("Hide")), func():
		if _title_visible: title_button_visibility_requested.emit(false)))
	_bind_help(_title_options[0], _localized("help_show_title", tr("Show the MOD button on TITLE.")))
	_bind_help(_title_options[1], _localized("help_hide_title", tr("Hide the MOD button without turning off mods.")))
	_settings_space(settings, 10)
	_settings_heading(settings, _localized("startup_recovery", tr("If the game stops starting")))
	var next_start := _settings_row(settings, _localized("next_start_caption", tr("Next start")))
	_safe_options.append(_settings_option(next_start, _localized("disable_safe_mode", tr("With mods")), _request_safe_mode.bind(false)))
	_safe_options.append(_settings_option(next_start, _localized("enable_safe_mode", tr("Without mods")), _request_safe_mode.bind(true)))
	_bind_help(_safe_options[0], _localized("help_resume_mods", tr("Load enabled mods the next time the game starts.")))
	_bind_help(_safe_options[1], _localized("help_safe_mode", tr("Start without mods. Keep installed mods and settings.")))
	_text(settings, _localized("safe_mode_hint", tr("Starts without mods until you turn them back on. Nothing is deleted.")), 21)
	_safe_badge = Kit.button(_localized("safe_mode_next_start_badge", tr("SAFE MODE")), _open_tab.bind(2), sound_requested.emit)
	_safe_badge.custom_minimum_size = Vector2(248, 40)
	_safe_badge.add_theme_font_override("font", Kit.UiType.font("system"))
	_safe_badge.add_theme_font_size_override("font_size", 19)
	_safe_badge.add_theme_color_override("font_color", Kit.LABEL_PINK)
	_safe_badge.clip_text = true
	var badge_plate := Kit.plate(Color.WHITE, 20)
	badge_plate.content_margin_left = 10
	badge_plate.content_margin_right = 10
	badge_plate.content_margin_top = 4
	badge_plate.content_margin_bottom = 4
	_safe_badge.add_theme_stylebox_override("normal", badge_plate)
	var badge_hover := badge_plate.duplicate() as StyleBoxFlat
	badge_hover.bg_color = Kit.BLUSH
	_safe_badge.add_theme_stylebox_override("hover", badge_hover)
	_safe_badge.add_theme_stylebox_override("pressed", badge_hover)
	add_child(_safe_badge)
	_bind_help(_safe_badge, _localized("help_safe_badge", tr("Open recovery options for the next start.")))
	_safe_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_safe_badge.offset_left = -278
	_safe_badge.offset_right = -30
	_safe_badge.offset_top = 38
	_safe_badge.offset_bottom = 78

	var story_page := HBoxContainer.new()
	story_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	story_page.add_theme_constant_override("separation", 64)
	pages.add_child(story_page)
	_pages.append(story_page)
	_campaign_list = VBoxContainer.new()
	_campaign_list.custom_minimum_size.x = 560
	_campaign_list.add_theme_constant_override("separation", 9)
	story_page.add_child(_campaign_list)
	var story_scroll := ScrollContainer.new()
	story_scroll.follow_focus = true
	story_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	story_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_page.add_child(story_scroll)
	_story_rows = VBoxContainer.new()
	_story_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_story_rows.add_theme_constant_override("separation", 18)
	story_scroll.add_child(_story_rows)
	_refresh_story()

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	footer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	footer.offset_right = -24
	footer.offset_bottom = 0
	_import = Kit.tab(_localized("import", tr("IMPORT")), import_requested.emit, sound_requested.emit, false, true)
	footer.add_child(_import)
	_bind_help(_import, _localized("help_import", tr("Choose a mod ZIP to install.")))
	var back := Kit.tab(_localized("back", tr("BACK")), _back, sound_requested.emit, false, true)
	footer.add_child(back)
	_bind_help(back, _localized("help_back", tr("Return to the previous screen.")))
	_dialog_scrim = ColorRect.new()
	_dialog_scrim.color = Color(0.1, 0.06, 0.09, 0.28)
	_dialog_scrim.hide()
	add_child(_dialog_scrim)
	_dialog_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog = Kit.confirmation(_localized("title", tr("MOD MENU")), "", _font)
	_dialog.ok_button_text = _localized("confirmation_yes", tr("YES"))
	_dialog.cancel_button_text = _localized("confirmation_no", tr("NO"))
	_dialog.get_label().hide()
	if _dialog.borderless:
		var frame := Kit.UiBases.stylebox("dialog.frame", Rect2(74, 52, 74, 52))
		frame.region_rect = Rect2(60, 32, 720, 316)
		_dialog.add_theme_stylebox_override("panel", frame)
	# AcceptDialog reserves space for its buttons using the minimum size of
	# its direct children. Let the wrapped labels contribute to that size.
	_dialog_copy = VBoxContainer.new()
	_dialog_copy.custom_minimum_size = Vector2(620, 172)
	_dialog_copy.alignment = BoxContainer.ALIGNMENT_CENTER
	_dialog_copy.add_theme_constant_override("separation", 16)
	_dialog_title = Kit.heading("", 46)
	_dialog_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dialog_copy.add_child(_dialog_title)
	_dialog_body = _text(_dialog_copy, "", 24)
	_dialog_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dialog.add_child(_dialog_copy)
	_dialog.visibility_changed.connect(func(): _dialog_scrim.visible = _dialog.visible)
	add_child(_dialog)
	_refresh()
	_refresh_locales()
	_open_tab(clampi(initial_tab, 0, _pages.size() - 1))

func _has_story() -> bool:
	return _composition.get("active", false) or not _conflicts.is_empty() or not _operations.is_empty() \
		or _campaigns.any(func(row: Dictionary) -> bool: return row.id != NATIVE_CAMPAIGN)


func _build_tabs() -> void:
	_clear(_tabs)
	_tab_buttons.clear()
	_tab_indices.assign([0, 3, 2] if _has_story() else [0, 2])
	var captions := {
		0: _localized("installed", tr("MODS")),
		3: _localized("story_tab", tr("STORY")),
		2: _localized("settings", tr("OPTIONS")),
	}
	for index in _tab_indices:
		var button := Kit.tab(captions[index], _open_tab.bind(index), sound_requested.emit)
		_tabs.add_child(button)
		match index:
			0: _bind_help(button, _localized("help_mods_tab", tr("Manage installed mods.")))
			3: _bind_help(button, _localized("help_story_tab", tr("Play mod stories and manage story changes.")))
			2: _bind_help(button, _localized("help_options_tab", tr("Change mod languages and startup options.")))
		_tab_buttons.append(button)


func _open_tab(index: int) -> void:
	_mod_subpage = ""
	_active_tab = index if _tab_indices.has(index) else 0
	_show_page(_active_tab)
	var tab_index := _tab_indices.find(_active_tab)
	if tab_index >= 0:
		_tab_buttons[tab_index].grab_focus()


func _show_page(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index and (i != 0 or not _rows.is_empty())
	_empty_page.visible = index == 0 and _rows.is_empty()
	_import.visible = index != 1
	for i in _tab_buttons.size():
		Kit.set_tab_selected(_tab_buttons[i], _tab_indices[i] == index or (index == 1 and _tab_indices[i] == 0))


func _back() -> void:
	if not _mod_subpage.is_empty():
		var old := _selected
		_open_tab(0)
		for row_button in _list.get_children():
			if row_button.get_meta(&"mod_id", "") == old:
				row_button.grab_focus()
				break
	else:
		back_requested.emit()


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _menu_action(caption: String, action: Callable, solid := false, quiet := false) -> Button:
	var control := Kit.button(caption, action, sound_requested.emit)
	var ink := Color("#8d8d8d") if quiet else Kit.LABEL_PINK
	var normal := Kit.plate(ink if solid else Color.WHITE, 23, ink, 2)
	var hover := Kit.plate(ink, 23)
	normal.content_margin_top = 2
	normal.content_margin_bottom = 2
	hover.content_margin_top = 2
	hover.content_margin_bottom = 2
	control.add_theme_stylebox_override("normal", normal)
	control.add_theme_stylebox_override("hover", hover)
	control.add_theme_stylebox_override("pressed", hover)
	control.add_theme_color_override("font_color", Color.WHITE if solid else ink)
	control.add_theme_color_override("font_hover_color", Color.WHITE)
	control.add_theme_color_override("font_pressed_color", Color.WHITE)
	control.add_theme_font_override("font", Kit.UiType.font("option"))
	control.add_theme_font_size_override("font_size", 20 if quiet else 24)
	control.custom_minimum_size.y = 38 if quiet else 46
	return control



func _bounded_action(caption: String, action: Callable) -> Button:
	var button := _menu_action(caption, action)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var font := button.get_theme_font("font")
	var pts := button.get_theme_font_size("font_size")
	button.custom_minimum_size.x = minf(880, ceilf(font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pts).x) + 44.0)
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_bind_help(button, caption)
	return button

func _package_tile(row: Dictionary, edge: float, empty := "MOD") -> PanelContainer:
	var tile := PanelContainer.new()
	tile.custom_minimum_size = Vector2(edge, edge)
	tile.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tint := Kit.LABEL_PINK if edge <= 40 and row.get("enabled", false) else Kit.BLUSH
	var plate := Kit.plate(tint, 6 if edge <= 40 else 14, Color.WHITE if edge <= 40 else tint, 2)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		plate.set_content_margin(side, 2 if edge <= 40 else 0)
	tile.add_theme_stylebox_override("panel", plate)
	var icon: Texture2D = row.get("icon")
	if icon:
		var picture := TextureRect.new()
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.texture = icon
		tile.add_child(picture)
	else:
		var label := Kit.heading(_localized("package_placeholder", "MOD") if empty == "MOD" else empty, 14 if edge <= 40 else 34)
		label.add_theme_color_override("font_color", Color.WHITE if edge <= 40 else Kit.LABEL_PINK)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tile.add_child(label)
	return tile


func _list_style(button: Button, row: Dictionary, selected: bool) -> void:
	var on := bool(row.get("enabled", false))
	var issue := not str(row.get("issue", "")).is_empty()
	var blue := Color("#55B5E8")
	var color := blue if selected else (Kit.LABEL_PINK if on else Color.WHITE)
	var border := color if selected or (on and not issue) else (Color("#B3245A") if issue else Color("#C4C4C4"))
	var ink := Color.WHITE if on or selected else (Color("#B3245A") if issue else Color("#9A9A9A"))
	var plate := Kit.plate(color, 29, border, 3 if issue and not selected else 2)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, plate if state == "normal" else Kit.plate(color.lightened(0.12), 29, border, 2))
	for label in button.find_children("*", "Label", true, false):
		label.add_theme_color_override("font_color", ink)


func _package_row(row: Dictionary) -> Button:
	var control := Kit.button("", _show.bind(row), sound_requested.emit)
	var on := bool(row.get("enabled", false))
	var issue := not str(row.get("issue", "")).is_empty()
	var state := _localized("power_on", tr("ON")) if on else _localized("power_off", tr("OFF"))
	control.accessibility_name = "%s, %s" % [row.get("title", row.id), state]
	control.set_meta(&"mod_id", row.id)
	control.set_meta(&"row", row)
	var wrap := MarginContainer.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.add_child(wrap)
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wrap.add_theme_constant_override("margin_left", 16)
	wrap.add_theme_constant_override("margin_right", 26)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 16)
	wrap.add_child(line)
	var tile := _package_tile(row, 40)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(tile)
	var title := Kit.heading(str(row.get("title", row.id)), 25)
	if _package_name_font == null:
		_package_name_font = FontVariation.new()
		_package_name_font.base_font = InstallerArt.font("FiraSansCondensed-SemiBold.ttf")
		_package_name_font.fallbacks = [Kit.UiType.font("option")]
	title.add_theme_font_override("font", _package_name_font)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(title)
	if on != bool(row.get("loaded", false)):
		line.add_child(Kit.heading("↻", 22))
	var mark := Kit.heading("!" if issue and on else state, 19)
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.add_theme_font_override("font", Kit.UiType.font("tab"))
	line.add_child(mark)
	_list_style(control, row, false)
	Kit.PlateGlow.include_children(control)
	return control


func _needs_attention(row: Dictionary) -> bool:
	return not str(row.get("issue", "")).is_empty()


func _refresh_list_controls() -> void:
	_clear(_mods_notice_row)
	_clear(_mods_filters)
	var message := ""
	if _safe_mode:
		message = _localized("safe_mode_banner", tr("Safe mode: mods will not load on the next start. Your mods and settings are kept."))
	else:
		var changes := _rows.filter(func(row: Dictionary) -> bool: return row.get("enabled", false) != row.get("loaded", false) and not _needs_attention(row)).size()
		if changes > 0:
			message = _localized("pending_restart_banner", tr("%d changes are waiting for a restart.")).replace("%d", str(changes))
	_mods_notice.visible = not message.is_empty()
	if _mods_notice.visible:
		var label := _text(_mods_notice_row, message, 23)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD
		if _safe_mode:
			var restore := _menu_action(_localized("load_mods_again", tr("Load mods again")), _request_safe_mode.bind(false), true)
			restore.custom_minimum_size.y = 44
			restore.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_mods_notice_row.add_child(restore)
	_mods_filters.visible = _rows.size() > 8
	if not _mods_filters.visible:
		_list_filter = 0
		return
	var issues := _rows.filter(_needs_attention).size()
	if issues == 0 and _list_filter == 3:
		_list_filter = 0
	var captions := [_localized("filter_all", tr("All")), _localized("filter_on", tr("On")),
		_localized("filter_off", tr("Off")), _localized("filter_needs_attention", tr("Needs attention (%d)")).replace("%d", str(issues))]
	for index in captions.size():
		var control := PlateControl.new()
		control.setup("option", captions[index], func():
			_list_filter = index
			_refresh()
			_mods_filters.get_child(index).grab_focus.call_deferred(),
			sound_requested.emit, index == _list_filter, {"width": 130})
		control.disabled = index == 3 and issues == 0
		_mods_filters.add_child(control)


func _shows_package(row: Dictionary) -> bool:
	match _list_filter:
		1: return row.get("enabled", false)
		2: return not row.get("enabled", false)
		3: return _needs_attention(row)
		_: return true


func _refresh() -> void:
	_clear(_list)
	_refresh_list_controls()
	var enabled := _rows.filter(func(row: Dictionary) -> bool: return row.get("enabled", false)).size()
	_count.text = "%d · %d %s" % [_rows.size(), enabled, _localized("power_on", tr("ON"))]
	_title_options[0].set_selected(_title_visible)
	_title_options[1].set_selected(not _title_visible)
	_safe_options[0].set_selected(not _safe_mode)
	_safe_options[1].set_selected(_safe_mode)
	_safe_badge.visible = _safe_mode
	var selected: Dictionary = {}
	var visible_rows := _rows.filter(_shows_package)
	for row: Dictionary in visible_rows:
		var id := str(row.get("id", ""))
		if id == _selected: selected = row
		_list.add_child(_package_row(row))
	if selected.is_empty() and not visible_rows.is_empty(): selected = visible_rows[0]
	_show(selected)
	if _mod_subpage.is_empty():
		_show_page(_active_tab)


func _data_line(parent: Control, caption: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	parent.add_child(row)
	var key := _text(row, caption, 24)
	key.custom_minimum_size.x = 280
	_text(row, value, 24).size_flags_horizontal = Control.SIZE_EXPAND_FILL



func _open_startup_report() -> void:
	for row: Dictionary in _rows:
		if _needs_attention(row):
			_open_technical(row)
			return
	for row: Dictionary in _rows:
		if row.id == _selected:
			_open_technical(row)
			return
	_open_technical({})

func _open_technical(row: Dictionary) -> void:
	_mod_subpage = "technical"
	_clear(_diagnostic_rows)
	_clear(_diagnostic_actions)
	var title := _localized("technical_info", tr("Technical info"))
	if not row.is_empty():
		title += " · " + str(row.get("title", row.id))
	_diagnostic_rows.add_child(Kit.section(title))
	if row.is_empty():
		for candidate: Dictionary in _rows:
			_diagnostic_rows.add_child(_menu_action(str(candidate.get("title", candidate.id)), _open_technical.bind(candidate)))
			_text(_diagnostic_rows, str(candidate.get("issue", "")), 23)
	else:
		_data_line(_diagnostic_rows, _localized("package_id", tr("Package ID")), str(row.id))
		_data_line(_diagnostic_rows, _localized("package_version", tr("Version")), str(row.get("version", "")))
		var order: Dictionary = row.get("order_reason", {})
		_data_line(_diagnostic_rows, _localized("load_order_title", tr("Load order")), str(row.get("load_position", 0)))
		_text(_diagnostic_rows, _localized("order_priority", tr("Priority: %d")).replace("%d", str(order.get("priority", 0))), 23)
		var requires: Array = order.get("requires", [])
		if not requires.is_empty():
			_text(_diagnostic_rows, _localized("order_requires", tr("Requires: %s")).replace("%s", ", ".join(requires)), 23)
		var before: Array = order.get("load_before", [])
		var after: Array = order.get("load_after", [])
		if not before.is_empty():
			_text(_diagnostic_rows, _localized("order_before", tr("Load before: %s")).replace("%s", ", ".join(before)), 23)
		if not after.is_empty():
			_text(_diagnostic_rows, _localized("order_after", tr("Load after: %s")).replace("%s", ", ".join(after)), 23)
		for replacement: Dictionary in row.get("visual_overrides", []):
			_data_line(_diagnostic_rows, _localized("replaced_images", tr("Replaced images")), "%s · %s" % [replacement.asset, replacement.result])
		for surface: Dictionary in row.get("surfaces", []):
			_data_line(_diagnostic_rows, surface.target, "%s · %s" % [surface.id, _surface_status(surface.state)])
		for conflict: Dictionary in row.get("surface_conflicts", []):
			_surface_conflict_controls(conflict)
		var issue := str(row.get("issue", ""))
		if issue.is_empty():
			issue = _localized("package_loaded_normally", tr("Loaded normally.")) if row.get("loaded", false) else _localized("package_not_loaded", tr("Not loaded."))
		_data_line(_diagnostic_rows, _localized("last_start_heading", tr("Last start")), issue)
		_diagnostic_actions.add_child(_bounded_action(_localized("copy_report", tr("Copy report")), func():
			DisplayServer.clipboard_set("%s · %s\n%s" % [row.id, row.get("version", ""), issue])))
	_show_page(1)
	var children := _diagnostic_actions.get_children()
	if children.is_empty():
		children = _diagnostic_rows.find_children("*", "Button", true, false)
	if not children.is_empty():
		children[0].grab_focus.call_deferred()


func _surface_status(state: String) -> String:
	match state:
		"selected": return _localized("surface_selected", tr("Selected"))
		"registered": return _localized("surface_registered", tr("Registered"))
		"mounted": return _localized("surface_mounted", tr("Mounted"))
		"conflict": return _localized("surface_conflict", tr("Conflict"))
		"shadowed": return _localized("surface_shadowed", tr("Not selected"))
		"unavailable": return _localized("surface_unavailable", tr("Slot not exposed by the replacement"))
		"invalid_factory": return _localized("surface_invalid_factory", tr("Factory failed; original UI kept where available"))
	return state


func _surface_conflict_controls(conflict: Dictionary) -> void:
	_data_line(_diagnostic_rows, _localized("surface_conflict", tr("Conflict")), conflict.target)
	var picker := OptionButton.new()
	Kit.PlateGlow.attach(picker)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.fit_to_longest_item = false
	picker.clip_text = true
	picker.add_item(_localized("surface_vanilla", tr("Keep original")))
	picker.set_item_metadata(0, "vanilla")
	for id: String in conflict.options:
		picker.add_item(id)
		picker.set_item_metadata(picker.item_count - 1, id)
	var selection := 0
	for i in picker.item_count:
		if picker.get_item_metadata(i) == conflict.next:
			selection = i
	picker.select(selection)
	_diagnostic_rows.add_child(picker)
	# Apply explicitly; changing focus or a dropdown selection never persists it.
	_diagnostic_rows.add_child(_bounded_action(_localized("surface_apply", tr("Apply on restart")), func():
		surface_resolution_requested.emit(conflict.id, str(picker.get_selected_metadata()))))


func _open_description(row: Dictionary) -> void:
	_mod_subpage = "description"
	_clear(_diagnostic_rows)
	_clear(_diagnostic_actions)
	_diagnostic_rows.add_child(Kit.section(str(row.get("title", row.id))))
	_text(_diagnostic_rows, str(row.get("description", "")), 24)
	_show_page(1)


func _show(row: Dictionary) -> void:
	_clear(_details)
	_selected = str(row.get("id", ""))
	for btn in _list.get_children():
		_list_style(btn, btn.get_meta(&"row"), btn.get_meta(&"mod_id") == _selected)
	if row.is_empty():
		return
	var id := _selected
	var enabled := bool(row.get("enabled", false))
	var loaded := bool(row.get("loaded", false))
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 30)
	_details.add_child(identity)
	identity.add_child(_package_tile(row, 168))
	var face := VBoxContainer.new()
	face.add_theme_constant_override("separation", 8)
	face.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_child(face)
	_heading = Kit.heading(str(row.get("title", id)), 42)
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	face.add_child(_heading)
	var author := str(row.get("author", ""))
	var byline := _localized("package_author", tr("by %s")).replace("%s", author) if not author.is_empty() else ""
	_text(face, byline + (" · " if not byline.is_empty() else "") + "v" + str(row.get("version", "")), 20)
	var power := HBoxContainer.new()
	power.add_theme_constant_override("separation", 6)
	face.add_child(power)
	var on := PlateControl.new()
	on.setup("option", _localized("power_on", tr("ON")), func():
		if not enabled:
			_confirm(_localized("turn_on_question", tr("Turn on “%s”?")).replace("%s", str(row.get("title", id))),
				activation_requested.emit.bind(id, true), _localized("turn_on_body", tr("Mods run with the same permissions as the game. Only turn on mods from people you trust. It starts after a restart."))),
		sound_requested.emit, enabled, {"width": 147})
	on.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	power.add_child(on)
	_bind_help(on, _localized("help_turn_on", tr("Turn on this mod after restarting the game.")))
	var off := PlateControl.new()
	off.setup("option", _localized("power_off", tr("OFF")), func():
		if enabled: activation_requested.emit(id, false), sound_requested.emit, not enabled, {"width": 147})
	off.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	power.add_child(off)
	_bind_help(off, _localized("help_turn_off", tr("Turn off this mod after restarting the game.")))
	var state: String
	if loaded:
		state = _localized("running_now", tr("Running now.")) if enabled else _localized("pending_off", tr("Turns off when you restart."))
	else:
		state = _localized("pending_on", tr("Turns on when you restart.")) if enabled else _localized("off_now", tr("Off."))
	var status_inset := MarginContainer.new()
	status_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_inset.add_theme_constant_override("margin_left", 16)
	power.add_child(status_inset)
	var status := _text(status_inset, state, 22)
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var issue := str(row.get("issue", ""))
	if not issue.is_empty():
		_text(_details, issue, 23).add_theme_color_override("font_color", Color("#B3245A"))
	var description := str(row.get("description", ""))
	var summary := _text(_details, description.get_slice("\n", 0), 24)
	summary.max_lines_visible = 3
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_details.add_child(space)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 16)
	_details.add_child(footer)
	var actions := HFlowContainer.new()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("h_separation", 16)
	footer.add_child(actions)
	var management := HBoxContainer.new()
	management.add_theme_constant_override("separation", 16)
	footer.add_child(management)
	if description.length() > 140:
		actions.add_child(_menu_action(_localized("read_more", tr("Read more")), _open_description.bind(row), true))
	if row.get("has_settings", false):
		var settings := _menu_action(_localized("package_settings", tr("Settings")), settings_requested.emit.bind(id))
		settings.disabled = not loaded or _safe_mode
		actions.add_child(settings)
	for campaign: Dictionary in row.get("campaigns", []):
		var play := _menu_action(_localized("play_campaign", tr("Play %s")).replace("%s", str(campaign.title)), campaign_requested.emit.bind(campaign.entry))
		play.disabled = not loaded or _safe_mode
		actions.add_child(play)
	var technical := _menu_action(_localized("technical_info", tr("Technical info")), _open_technical.bind(row), false, true)
	management.add_child(technical)
	_bind_help(technical, _localized("help_technical", tr("View this mod’s version, dependencies and diagnostics.")))
	var remove := _menu_action(_localized("remove_package", tr("Remove…")), func():
		_confirm(_localized("remove_question", tr("Remove “%s”?")).replace("%s", str(row.get("title", id))),
			remove_requested.emit.bind(id), _localized("remove_body", tr("Saves that require this package may not load."))), false, true)
	management.add_child(remove)
	_bind_help(remove, _localized("help_remove", tr("Uninstall this package. Saves are kept.")))

func _bind_help(control: Control, description: String) -> void:
	if is_instance_valid(_help_chip):
		_help_chip.bind_control(control, description)


func dismiss_help() -> void:
	if is_instance_valid(_help_chip):
		_help_chip.dismiss()


var _pending: Callable

func _confirm(message: String, action: Callable, body := "") -> void:
	dismiss_help()
	if _dialog.visible: return
	_pending = action
	_dialog_title.text = message
	_dialog_body.text = body
	_dialog_body.visible = not body.is_empty()
	# Shape the labels at the final content width before Godot sizes the
	# popup, including when a long warning follows a short one.
	var frame := _dialog.get_theme_stylebox("panel")
	var width := maxf(_dialog_copy.custom_minimum_size.x, _dialog.min_size.x - frame.get_minimum_size().x)
	for label: Label in [_dialog_title, _dialog_body]:
		label.size.x = width
		label.get_line_count()
	if not _dialog.confirmed.is_connected(_accept): _dialog.confirmed.connect(_accept)
	_dialog.popup_centered()

func _accept() -> void:
	var action := _pending
	_pending = Callable()
	if action.is_valid(): action.call()

func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and not _dialog.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()
