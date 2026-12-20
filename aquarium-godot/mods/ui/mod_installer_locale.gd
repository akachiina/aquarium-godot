extends RefCounted
## Data-only projection of a previously consented installer locale. Never
## mounts a pack or launches mod scripts while game assets need repair.
const Locales := preload("res://mods/mod_locale.gd")
const Manifest := preload("res://mods/mod_manifest.gd")
const Regions := preload("res://mods/ui/mod_ui_regions.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const InstallerArt := preload("res://installation/ui/installer_art.gd")
const LIMIT := 8 * 1024 * 1024

static func save_record(path: String, record: Dictionary) -> bool:
	var data := var_to_bytes(record)
	if data.size() > LIMIT:
		return false
	var temp := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_buffer(data)
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	if written and DirAccess.rename_absolute(temp, path) == OK:
		return true
	DirAccess.remove_absolute(temp)
	return false

static func load_record(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > LIMIT:
		return {}
	var record: Variant = bytes_to_var(file.get_buffer(file.get_length()))
	return record if record is Dictionary and record.get("version") == 1 else {}

static func apply(record: Dictionary) -> Locales:
	var owner: Variant = record.get("owner")
	var locale: Variant = record.get("locale")
	var messages: Variant = record.get("messages", {})
	var sheets: Variant = record.get("sheets", {})
	if not owner is String or not Manifest.valid_id(owner) or not locale is String or not messages is Dictionary \
			or messages.size() > 256 or not sheets is Dictionary or sheets.size() > 24:
		return null
	var filtered := {}
	for key in messages:
		if key is String and key.begins_with("installer.") and messages[key] is String and messages[key].length() <= 4000:
			filtered[key] = messages[key]
	# Keep the locale active for authored regions even without dynamic strings.
	if filtered.is_empty():
		filtered["installer._registered"] = ""
	var catalog := Locales.new()
	if not catalog.register(owner, locale, "Installer", filtered, {}):
		return null
	for name in sheets:
		if not name is String or "/" in name or not Manifest.relative_path(name) or not name.ends_with(".png"):
			continue
		var sheet: Variant = sheets[name]
		if not sheet is Dictionary or not sheet.get("fingerprint") is String or not sheet.get("edits") is Array \
				or not sheet.get("resources") is Dictionary:
			continue
		var fingerprint: String = sheet.fingerprint
		var edits := Regions.normalize(fingerprint, sheet.edits)
		if edits.is_empty():
			continue
		var loader := func(resource: String, extent: Vector2i) -> Image:
			var bytes: Variant = sheet.resources.get(resource)
			if not bytes is PackedByteArray or bytes.size() < 24:
				return null
			# PNG IHDR dimensions are big-endian. Reject before allocating a decoded buffer.
			var header: PackedByteArray = bytes.slice(16, 24)
			header.reverse()
			if Vector2i(header.decode_u32(4), header.decode_u32(0)) != extent:
				return null
			var image := Image.new()
			if image.load_png_from_buffer(bytes) != OK or image.get_size() != extent:
				return null
			image.convert(Image.FORMAT_RGBA8)
			return image
		var path: String = InstallerArt.DIR + name
		var composed := Regions.compose(path, fingerprint, edits, loader)
		if composed.ok and ImageSource.register_skin(owner, path, composed.image):
			InstallerArt.invalidate_texture(name.get_basename())
	return catalog
