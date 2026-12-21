extends OptionButton
## Optional UI language selector. The selected locale never replaces the
## underlying Japanese/English asset pack used by CONFIG.
signal preference_failed

const Kit := preload("res://mods/ui/ui_kit.gd")

var _choices: Array[Dictionary]
var _current: String
var _persist: Callable
var _translate: Callable

func setup(choices: Array[Dictionary], current: String, persist: Callable, translate: Callable) -> void:
	_choices = choices
	_current = current
	_persist = persist
	_translate = translate
	Kit.style_selector(self)
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item_selected.connect(_select_locale)
	_refresh()

func _text(key: String, fallback: String) -> String:
	return str(_translate.call(_current, "aquarium.config." + key, fallback)) if _translate.is_valid() else fallback

func _refresh() -> void:
	clear()
	accessibility_name = _text("mod_interface_language", tr("Mod interface language"))
	tooltip_text = accessibility_name
	add_item(_text("source_language", tr("Use original text")))
	set_item_metadata(0, "")
	var selection := 0
	for choice: Dictionary in _choices:
		var index := item_count
		add_item(choice.name)
		set_item_metadata(index, choice.locale)
		if choice.locale == _current:
			selection = index
	select(selection)
	# The trigger shows which setting it controls as well as the value.
	text = "%s: %s" % [accessibility_name, get_item_text(selection)]

func _select_locale(index: int) -> void:
	var wanted := str(get_item_metadata(index))
	if _persist.is_valid() and _persist.call(wanted):
		_current = wanted
	else:
		preference_failed.emit()
	_refresh()
