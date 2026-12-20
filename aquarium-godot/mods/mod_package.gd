extends RefCounted
## Inspect a distribution before copying or mounting it. Format 1 is a
## stored ZIP with a Godot 4.8 pack; extraction never uses archive paths.
const Manifest := preload("res://mods/mod_manifest.gd")
const MAX_PACK := 256 * 1024 * 1024
const MAX_FILES := 8192
const MAX_ICON_BYTES := 1024 * 1024
const MAX_ICON_SIZE := 512
const BUFFER := 256 * 1024
const ZIP_END := 0x06054b50
const ZIP_CENTRAL := 0x02014b50
const ZIP_LOCAL := 0x04034b50
const PCK_MAGIC := 0x43504447
const ENGINE_EXPORT_METADATA := ["project.binary", ".godot/uid_cache.bin", ".godot/global_script_class_cache.cfg"]

static func inspect_zip(source: FileAccess) -> Dictionary:
	if source == null or source.get_length() < 22 or source.get_length() > MAX_PACK + Manifest.MAX_BYTES + MAX_ICON_BYTES + 8192:
		return Manifest.fail("The ZIP is missing or too large.")
	var end := source.get_length() - 22
	source.seek(end)
	if source.get_32() != ZIP_END or source.get_32() != 0:
		return Manifest.fail("Expected a single ZIP.")
	var count := source.get_16()
	if count not in [2, 3] or source.get_16() != count:
		return Manifest.fail("Expected a manifest, a PCK, and optionally an icon.")
	var directory_size := source.get_32()
	var directory := source.get_32()
	if source.get_16() != 0 or directory + directory_size != end:
		return Manifest.fail("The ZIP directory is unsupported.")
	var members := {}
	var ranges: Array[Vector2i] = []
	source.seek(directory)
	for i in count:
		if source.get_position() + 46 > end or source.get_32() != ZIP_CENTRAL:
			return Manifest.fail("The ZIP directory is incomplete.")
		source.get_32() # versions
		var flags := source.get_16()
		if (flags & ~2048) != 0 or source.get_16() != 0:
			return Manifest.fail("Store the ZIP members without compression or encryption.")
		source.get_32() # time and date
		var crc := source.get_32()
		var size := source.get_32()
		if source.get_32() != size:
			return Manifest.fail("A ZIP member size does not match.")
		var name_size := source.get_16()
		var extra := source.get_16()
		var comment := source.get_16()
		if source.get_16() != 0:
			return Manifest.fail("Split ZIP archives are unsupported.")
		source.get_16() # internal attributes
		source.get_32() # external attributes
		var local := source.get_32()
		var next := source.get_position() + name_size + extra + comment
		if name_size > 16 or next > end or local + 30 > directory:
			return Manifest.fail("A ZIP member points outside the archive.")
		var name := source.get_buffer(name_size).get_string_from_ascii()
		if name not in ["manifest.json", "content.pck", "icon.png"] or members.has(name):
			return Manifest.fail("The ZIP may only contain manifest.json, content.pck and icon.png.")
		var maximum := MAX_PACK if name == "content.pck" else (MAX_ICON_BYTES if name == "icon.png" else Manifest.MAX_BYTES)
		if size < 1 or size > maximum:
			return Manifest.fail("A package member is empty or too large.")
		source.seek(local)
		if source.get_32() != ZIP_LOCAL:
			return Manifest.fail("A local ZIP header is missing.")
		source.get_16() # version
		if source.get_16() != flags or source.get_16() != 0:
			return Manifest.fail("The ZIP headers disagree.")
		source.get_32() # time and date
		if source.get_32() != crc or source.get_32() != size or source.get_32() != size \
				or source.get_16() != name_size:
			return Manifest.fail("The ZIP headers disagree.")
		var local_extra := source.get_16()
		if source.get_buffer(name_size).get_string_from_ascii() != name:
			return Manifest.fail("The ZIP member names disagree.")
		var start := source.get_position() + local_extra
		if start + size > directory:
			return Manifest.fail("A ZIP member overlaps the directory.")
		for bounds in ranges:
			if local < bounds.y and start + size > bounds.x:
				return Manifest.fail("ZIP members overlap.")
		ranges.append(Vector2i(local, start + size))
		members[name] = {"at": start, "size": size}
		source.seek(next)
	if source.get_position() != end or not members.has("manifest.json") or not members.has("content.pck"):
		return Manifest.fail("The ZIP directory does not contain the required package members.")
	var raw: Dictionary = members["manifest.json"]
	source.seek(raw.at)
	var manifest_text := source.get_buffer(raw.size).get_string_from_utf8()
	var parsed := Manifest.parse(manifest_text)
	if not parsed.ok:
		return parsed
	var icon := PackedByteArray()
	if members.has("icon.png"):
		source.seek(members["icon.png"].at)
		icon = source.get_buffer(members["icon.png"].size)
		if icon_image(icon) == null:
			return Manifest.fail("The icon must be a valid PNG of at most 512 × 512 pixels.")
	return {"ok": true, "manifest": parsed, "text": manifest_text, "pack": members["content.pck"], "icon": icon}

static func icon_image(bytes: PackedByteArray) -> Image:
	if bytes.size() < 24 or bytes.size() > MAX_ICON_BYTES \
			or bytes.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]) \
			or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
		return null
	var width := (int(bytes[16]) << 24) | (int(bytes[17]) << 16) | (int(bytes[18]) << 8) | int(bytes[19])
	var height := (int(bytes[20]) << 24) | (int(bytes[21]) << 16) | (int(bytes[22]) << 8) | int(bytes[23])
	if width <= 0 or height <= 0 or width > MAX_ICON_SIZE or height > MAX_ICON_SIZE:
		return null
	var image := Image.new()
	return image if image.load_png_from_buffer(bytes) == OK and image.get_size() == Vector2i(width, height) else null

static func copy_member(source: FileAccess, member: Dictionary, destination: String) -> bool:
	var target := FileAccess.open(destination, FileAccess.WRITE)
	if target == null:
		return false
	source.seek(member.at)
	var remaining: int = member.size
	while remaining > 0:
		var count := mini(remaining, BUFFER)
		var buffer := source.get_buffer(count)
		if buffer.size() != count or not target.store_buffer(buffer):
			target.close()
			return false
		remaining -= count
	target.close()
	return true

## The supported, unencrypted Godot 4.8 PCK directory format. This is a
## prefix and compatibility check, not a sandbox or a signature check.
static func inspect_pack(path: String, manifest: Dictionary, claimed := {}) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 44 or file.get_length() > MAX_PACK:
		return Manifest.fail("The Godot pack is missing or its size is invalid.")
	if file.get_32() != PCK_MAGIC or file.get_32() != 4 or file.get_32() != 4 or file.get_32() != 8:
		return Manifest.fail("Export the PCK with Godot 4.8.")
	file.get_32() # patch
	if file.get_32() != 2:
		return Manifest.fail("Encrypted, sparse and embedded packs are unsupported.")
	var base := file.get_64()
	var directory := file.get_64()
	if base < 40 or directory < base or directory > file.get_length() - 4:
		return Manifest.fail("The pack directory is invalid.")
	file.seek(directory)
	var count := file.get_32()
	if count < 1 or count > MAX_FILES:
		return Manifest.fail("The pack contains an invalid number of files.")
	var prefix: String = Manifest.CONTENT_ROOT.trim_prefix("res://") + manifest.id + "/"
	var seen := {}
	var paths: Array[String] = []
	for i in count:
		var length := file.get_32()
		if length < 1 or length > 256 or file.get_position() + length + 36 > file.get_length():
			return Manifest.fail("A pack directory entry is incomplete.")
		var raw := file.get_buffer(length)
		var nul := raw.find(0)
		if nul >= 0:
			for j in range(nul, raw.size()):
				if raw[j] != 0:
					return Manifest.fail("The pack contains an invalid resource name.")
			raw.resize(nul)
		var name := raw.get_string_from_utf8().trim_prefix("res://")
		var offset := file.get_64()
		var size := file.get_64()
		file.get_buffer(16) # Godot's per-file digest
		var flags := file.get_32()
		if offset < 0 or size < 0 or offset > directory - base or size > directory - base - offset or flags != 0:
			return Manifest.fail("Unsupported or truncated resource in the pack.")
		var canonical := name.to_lower()
		if not Manifest.relative_path(name) or seen.has(canonical):
			return Manifest.fail("The pack contains duplicate or invalid resource paths.")
		seen[canonical] = name
		if name.get_extension().to_lower() in ["gdextension", "dll", "so", "dylib"]:
			return Manifest.fail("Native extensions are not part of mod package format 1.")
		if name in ENGINE_EXPORT_METADATA:
			# The exporter includes these files automatically. Mounting must
			# preserve the host's entries, so they cannot define this mod's API.
			continue
		if not name.begins_with(prefix) and not name.begins_with(".godot/imported/") \
				and not name.begins_with(".godot/exported/"):
			return Manifest.fail("A resource is outside the mod prefix.")
		if claimed.has(canonical) or FileAccess.file_exists("res://" + name):
			return Manifest.fail("A resource path conflicts with the host or an active mod.")
		paths.append(canonical)
	var entry_path: String = prefix + manifest.entry
	var remapped := entry_path + ".remap"
	if seen.get(entry_path.to_lower()) != entry_path and seen.get(remapped.to_lower()) != remapped:
		return Manifest.fail("The mod entry script was not exported into the pack.")
	return {"ok": true, "paths": paths}
