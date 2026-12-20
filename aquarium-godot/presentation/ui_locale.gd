extends RefCounted
## Active optional interface locale. The native JP/EN choice still supplies
## original art, table layouts, voice and fallback text independently.
const Locales := preload("res://mods/mod_locale.gd")
static var _catalog: Locales
static var _tag := ""
static var _format_tokens: RegEx

static func select(catalog: Locales, tag: String) -> void:
	_catalog = catalog
	_tag = Locales.normalize(tag) if catalog != null and catalog.supports("ui", tag) else ""

static func text(key: String, fallback: String) -> String:
	return fallback if _tag.is_empty() else _catalog.resolve_ui(_tag, key, fallback)

## Keep the machine decision (including compatibility) in the save system;
## only localize its user-facing diagnostic at the last step.
const SAVE_ERRORS := {
	"The save has invalid campaign metadata.": "invalid_metadata",
	"Enable the mod that supplies this campaign and restart the game.": "missing_mod",
	"This save requires a different revision of the mod campaign.": "revision",
	"Restore the required story composition before loading this save.": "missing_composition",
	"This save requires a different story composition.": "composition_revision",
	"The save has invalid campaign history.": "invalid_history",
	"A required campaign chapter is unavailable.": "missing_chapter",
	"Could not resume the suspended game. Its data was kept.": "suspend_kept",
}

static func save_error(reason: String) -> String:
	var stock := TranslationServer.translate(reason)
	return text("aquarium.error.save." + str(SAVE_ERRORS[reason]), stock) if SAVE_ERRORS.has(reason) else stock

## Native callers keep their format values. Incompatible third-party
## printf tokens fall back rather than throwing inside an original screen.
static func template(key: String, fallback: String) -> String:
	var resolved := text(key, fallback)
	if resolved == fallback:
		return fallback
	if _format_tokens == null:
		_format_tokens = RegEx.create_from_string("%(?:%|[-+ #0]*[0-9]*(?:\\.[0-9]+)?[sdiouxXfFeEgGcv])")
	return resolved if _signature(resolved) == _signature(fallback) else fallback

static func _signature(value: String) -> Array[String]:
	var result: Array[String] = []
	var offset := 0
	for token: RegExMatch in _format_tokens.search_all(value):
		if "%" in value.substr(offset, token.get_start() - offset):
			result.append("invalid")
		var specifier := token.get_string().right(1)
		# Escaping percent signs does not consume a substitution value.
		if specifier != "%":
			result.append(specifier)
		offset = token.get_end()
	if "%" in value.substr(offset):
		result.append("invalid")
	return result
