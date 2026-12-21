extends RefCounted
## Bounds the original file and decoded pixels before asking the engine to decode.
## Keep only a small private re-encoded copy, so the source can be moved or deleted.
const MAX_SOURCE := 12 * 1024 * 1024
const MAX_PIXELS := 8 * 1024 * 1024
const MAX_STORED := 640 * 1024
const JPEG_SOF := [192, 193, 194, 195, 197, 198, 199, 201, 202, 203, 205, 206, 207]


static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > MAX_SOURCE:
		return {}
	var bytes := file.get_buffer(file.get_length())
	file.close()
	var png := bytes.size() >= 24 and bytes.slice(0, 8).hex_encode() == "89504e470d0a1a0a"
	var extent := _extent(bytes, png)
	if extent.x <= 0 or extent.y <= 0 or maxi(extent.x, extent.y) > 8192 \
			or extent.x * extent.y > MAX_PIXELS:
		return {}
	var image := Image.new()
	var err := image.load_png_from_buffer(bytes) if png else image.load_jpg_from_buffer(bytes)
	if err != OK or image.is_empty():
		return {}
	var size := image.get_size()
	var fit := minf(1.0, 1024.0 / maxi(size.x, size.y))
	if fit < 1.0:
		image.resize(maxi(1, roundi(size.x * fit)), maxi(1, roundi(size.y * fit)), Image.INTERPOLATE_LANCZOS)
	var encoded := image.save_png_to_buffer() if png else image.save_jpg_to_buffer(0.86)
	while encoded.size() > MAX_STORED:
		image.resize(maxi(1, int(image.get_width() * 0.8)), maxi(1, int(image.get_height() * 0.8)), Image.INTERPOLATE_LANCZOS)
		encoded = image.save_png_to_buffer() if png else image.save_jpg_to_buffer(0.86)
	if encoded.is_empty():
		return {}
	return {"format": "png" if png else "jpg", "payload": Marshalls.raw_to_base64(encoded)}


static func texture(format: String, payload: String) -> ImageTexture:
	if payload.is_empty() or payload.length() > MAX_STORED * 4 / 3 + 4:
		return null
	var bytes := Marshalls.base64_to_raw(payload)
	var extent := _extent(bytes, format == "png")
	if extent.x <= 0 or extent.y <= 0 or maxi(extent.x, extent.y) > 1024:
		return null
	var image := Image.new()
	var err := image.load_png_from_buffer(bytes) if format == "png" else image.load_jpg_from_buffer(bytes)
	return ImageTexture.create_from_image(image) if err == OK and not image.is_empty() else null


static func _u16(bytes: PackedByteArray, i: int) -> int:
	return (int(bytes[i]) << 8) | int(bytes[i + 1])


static func _extent(bytes: PackedByteArray, png: bool) -> Vector2i:
	var n := bytes.size()
	if png:
		if n < 24 or bytes.slice(0, 8).hex_encode() != "89504e470d0a1a0a" \
				or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
			return Vector2i.ZERO
		return Vector2i((_u16(bytes, 16) << 16) | _u16(bytes, 18),
			(_u16(bytes, 20) << 16) | _u16(bytes, 22))
	if n < 4 or _u16(bytes, 0) != 0xffd8:
		return Vector2i.ZERO
	var i := 2
	while i + 3 < n and i < 1024 * 1024:
		if bytes[i] != 0xff:
			break
		i += 1
		while i + 2 < n and bytes[i] == 0xff:
			i += 1
		var marker := bytes[i]
		i += 1
		if marker == 0xda or marker == 0xd9 or i + 2 > n:
			break
		var length := _u16(bytes, i)
		if length < 2 or i + length > n:
			break
		if marker in JPEG_SOF and length >= 8:
			return Vector2i(_u16(bytes, i + 5), _u16(bytes, i + 3))
		i += length
	return Vector2i.ZERO
