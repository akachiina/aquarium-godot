extends RefCounted

const Images := preload("frame_image.gd")
const MODES := ["black", "solid", "theme", "image"]
const NativeFrame := preload("native_frame.gd")
const TITLE_ART := "title_art"
const THEMES := {TITLE_ART: ["Original Title Art", "オリジナルタイトルロゴ"]}
const PRESETS := ["#684f5d", "#536b79", "#253a4c", "#212127"]


static func register(api: RefCounted) -> bool:
	var owner: WeakRef = weakref(api)
	var cache := {}
	return api.register_window_frame(TITLE_ART, THEMES[TITLE_ART][0], func() -> Dictionary:
		# Build only on selection, then share the textures between preview and live frame.
		if not cache.has("style"):
			var io: RefCounted = owner.get_ref()
			cache.style = NativeFrame.style(io) if io != null else {}
		return cache.style)


static func make(api: RefCounted, jp: bool, read_prefs: Callable, commit: Callable, effective: Callable,
		restore: Callable, host_restore: bool) -> Control:
	var ui: RefCounted = api.ui()
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 58)
	var form := _column(cols)
	var guide := _column(cols)
	form.add_child(ui.make_section("画面の枠" if jp else "Window frame"))
	guide.add_child(ui.make_section("プレビュー" if jp else "Frame preview"))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	form.add_child(line)
	var settings := _column(form)
	var status := _label(ui, "", 24)
	form.add_child(status)
	var examples := HBoxContainer.new()
	examples.add_theme_constant_override("separation", 16)
	guide.add_child(examples)
	guide.add_child(_label(ui, "枠は余白にだけ表示されます。ゲーム画面は常に 16:9 です。" if jp else
		"The frame fills only the spare space. It never covers the 16:9 game picture.", 26))
	var modes: Array[Button] = []
	var refresh := func() -> void:
		var current: Dictionary = read_prefs.call()
		for i in modes.size():
			ui.set_tab_selected(modes[i], MODES[i] == current.frame_mode)
		for child: Node in examples.get_children():
			examples.remove_child(child)
			child.queue_free()
		var style: Dictionary = effective.call()
		_example(api, ui, examples, style, "横長 · 21:9" if jp else "Wide · 21:9", 21.0 / 9, true)
		_example(api, ui, examples, style, "縦長 · 3:4" if jp else "Tall · 3:4", 0.75, false)
	var update := func(delta: Dictionary) -> bool:
		var next: Dictionary = read_prefs.call().duplicate()
		next.merge(delta, true)
		if not commit.call(next):
			status.text = "枠を保存できませんでした。" if jp else "Could not save the frame."
			return false
		status.text = ""
		refresh.call()
		return true
	var rebuild := func() -> void:
		for child: Node in settings.get_children():
			settings.remove_child(child)
			child.queue_free()
		var current: Dictionary = read_prefs.call()
		match current.frame_mode:
			"solid":
				var palette := HBoxContainer.new()
				palette.add_theme_constant_override("separation", 12)
				settings.add_child(_label(ui, "色のプリセット" if jp else "Color presets"))
				settings.add_child(palette)
				var custom := LineEdit.new()
				custom.text = current.frame_color
				custom.max_length = 7
				custom.placeholder_text = "#RRGGBB"
				custom.custom_minimum_size = Vector2(250, 52)
				_style_color_entry(ui, custom)
				for i in PRESETS.size():
					var hex: String = PRESETS[i]
					var swatch := ColorRect.new()
					swatch.color = Color.html(hex)
					swatch.custom_minimum_size = Vector2(62, 42)
					swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
					var choose: Button = ui.make_option(["Pink", "Sky", "Deep blue", "Ink"][i] if not jp else
						["桃色", "空色", "紺色", "墨色"][i], func() -> void:
							if update.call({"frame_color": hex}):
								custom.text = hex)
					choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					choose.custom_minimum_size.y = 54
					var group := VBoxContainer.new()
					group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					group.add_child(swatch)
					group.add_child(choose)
					palette.add_child(group)
				settings.add_child(_label(ui, "カスタム色 (HEX)" if jp else "Custom color (HEX)"))
				var custom_row := HBoxContainer.new()
				custom_row.add_theme_constant_override("separation", 12)
				settings.add_child(custom_row)
				custom_row.add_child(custom)
				var apply := func() -> void:
					var value := custom.text.strip_edges()
					if value.length() == 7 and value.begins_with("#") and Color.html_is_valid(value):
						update.call({"frame_color": value.to_lower()})
					else:
						status.text = "#RRGGBB の形式で入力してください。" if jp else "Enter a color like #684f5d."
				var apply_btn: Button = ui.make_option("適用" if jp else "Apply", apply)
				apply_btn.custom_minimum_size = Vector2(150, 52)
				custom_row.add_child(apply_btn)
				custom.text_submitted.connect(func(_value: String): apply.call())
			"theme":
				settings.add_child(_label(ui, "テーマ" if jp else "Choose a theme"))
				var picker: OptionButton = ui.make_selector()
				picker.custom_minimum_size.y = 55
				settings.add_child(picker)
				var selected := -1
				for row: Dictionary in api.window_frames():
					var title: String = row.caption
					var own: String = row.id.get_slice("/", 1)
					if jp and row.owner == api.mod_id() and THEMES.has(own):
						title = THEMES[own][1]
					picker.add_item(title)
					var index := picker.item_count - 1
					picker.set_item_metadata(index, row.id)
					if row.id == current.frame_theme:
						selected = index
				picker.select(selected)
				picker.item_selected.connect(func(index: int) -> void:
					if not update.call({"frame_theme": picker.get_item_metadata(index)}):
						picker.select(selected))
				settings.add_child(_label(ui, "他の MOD のテーマもここに表示されます。" if jp else
					"Themes supplied by other active mods appear here. Missing themes fall back to black.", 24))
			"image":
				var pick: Button = ui.make_option("画像を選ぶ…" if jp else "Choose image…", func() -> void:
					var dialog := FileDialog.new()
					dialog.title = "枠の画像を選ぶ" if jp else "Choose an image for the frame"
					dialog.use_native_dialog = true
					dialog.access = FileDialog.ACCESS_FILESYSTEM
					dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
					dialog.add_filter("*.png,*.jpg,*.jpeg", "PNG / JPEG")
					form.add_child(dialog)
					dialog.canceled.connect(dialog.queue_free)
					dialog.file_selected.connect(func(path: String) -> void:
						dialog.hide()
						var imported := Images.read(path)
						if imported.is_empty():
							status.text = "画像を読み込めませんでした (PNG/JPEG、最大 8 MP、12 MB)。" if jp else \
								"Could not open image. Use PNG/JPEG up to 8 MP and 12 MB."
						else:
							if update.call({"frame_payload": imported.payload, "frame_format": imported.format}):
								status.text = "画像を適用しました。" if jp else "Image applied."
						dialog.queue_free())
					dialog.popup_centered_ratio(0.72))
				pick.custom_minimum_size = Vector2(240, 54)
				pick.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				settings.add_child(pick)
				settings.add_child(_label(ui, "画像は切り抜いて表示します。元のファイルは変更しません。" if jp else
					"Images fill the margins without stretching. The original file is left alone.", 24))
			_:
				settings.add_child(_label(ui, "ゲーム本来の黒い余白を使います。" if jp else
					"Use the game's original black margins."))
	var names := ["黒", "単色", "テーマ", "画像"] if jp else ["Black", "Color", "Theme", "Image"]
	for i in MODES.size():
		var mode: String = MODES[i]
		var button: Button = ui.make_option(names[i], func() -> void:
			if update.call({"frame_mode": mode}):
				rebuild.call())
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 54
		modes.append(button)
		line.add_child(button)
	if not host_restore:
		var defaults: Button = ui.make_option("初期設定に戻す" if jp else "Restore defaults", func() -> void:
			if restore.call():
				refresh.call()
				rebuild.call())
		defaults.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		defaults.custom_minimum_size = Vector2(220, 48)
		form.add_child(defaults)
	refresh.call()
	rebuild.call()
	return cols


static func _style_color_entry(ui: RefCounted, field: LineEdit) -> void:
	var model: PanelContainer = ui.make_panel()
	var plate := model.get_theme_stylebox("panel") as StyleBoxFlat
	if plate != null:
		var base := plate.duplicate() as StyleBoxFlat
		base.border_color = Color("#f587aa")
		base.set_border_width_all(2)
		base.set_corner_radius_all(23)
		field.add_theme_stylebox_override("normal", base)
		var focus := base.duplicate() as StyleBoxFlat
		focus.draw_center = false
		focus.border_color = Color("#83bdd7")
		focus.set_border_width_all(3)
		field.add_theme_stylebox_override("focus", focus)
	model.free()
	field.add_theme_color_override("font_color", Color("#423940"))
	field.add_theme_color_override("font_placeholder_color", Color("#8d7580"))
	field.add_theme_color_override("caret_color", Color("#423940"))


static func _example(api: RefCounted, ui: RefCounted, parent: HBoxContainer, style: Dictionary,
		title: String, ratio: float, wide: bool) -> void:
	var col := _column(parent)
	if not wide:
		col.size_flags_horizontal = Control.SIZE_SHRINK_END
		col.custom_minimum_size.x = 230
	col.add_child(_label(ui, title, 23))
	var preview: Control = api.make_window_frame_preview(style, ratio)
	preview.custom_minimum_size = Vector2(0, 218 if wide else 296)
	var caption := _label(ui, "16:9", 26)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_color_override("font_color", Color.WHITE)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(caption)
	col.add_child(preview)


static func _column(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	return box


static func _label(ui: RefCounted, caption: String, font_size := 27) -> Label:
	var label: Label = ui.make_label(caption)
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
