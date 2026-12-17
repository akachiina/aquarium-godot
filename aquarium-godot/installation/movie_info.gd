extends RefCounted
## What the importer needs to know about the installed movie files: how long each plays and how
## big it is. Only headers are read. Names are lower case (scripts spell them in any case).
## .nmv: presentation/nmv_reader.gd. .wmv: the ASF file properties object (play duration minus
## preroll), written from the container layout, not from any tool.

const NmvReader := preload("res://presentation/nmv_reader.gd")
const ASF_HEADER := [0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C]
const ASF_FILE_PROPERTIES := [0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11, 0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65]
const ASF_STREAM_PROPERTIES := [0x91, 0x07, 0xDC, 0xB7, 0xB7, 0xA9, 0xCF, 0x11, 0x8E, 0xE6, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65]
const ASF_VIDEO_STREAM := [0xC0, 0xEF, 0x19, 0xBC, 0x4D, 0x5B, 0xCF, 0x11, 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B]
const ASF_READ := 65536


## {name: {kind: "nmv"|"video", ms, w, h, scale}} for every readable file of `root`/movie.
static func scan(root: String) -> Dictionary:
	var found := {}
	var dir := root.path_join("movie")
	for file: String in DirAccess.get_files_at(dir):
		var lower := file.to_lower()
		var path := dir.path_join(file)
		if lower.ends_with(".nmv"):
			var h := NmvReader.header(path)
			if not h.is_empty():
				found[lower] = {"kind": "nmv", "ms": h.last_ms, "w": h.width, "h": h.height, "scale": h.render_scale}
		elif lower.ends_with(".mp4"):
			var mp4 := mp4_info(path)
			if not mp4.is_empty():
				found[lower] = {"kind": "video", "ms": mp4.ms, "w": mp4.w, "h": mp4.h, "scale": 100}
		elif lower.ends_with(".wmv"):
			var ms := asf_duration_ms(path)
			var size := asf_video_size(path)
			if ms > 0 and size.x > 0:
				found[lower] = {"kind": "video", "ms": ms, "w": size.x, "h": size.y, "scale": 100}
	return found


## Play duration in milliseconds from an ASF header, or 0 when it cannot be read.
static func asf_duration_ms(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var b := f.get_buffer(ASF_READ)
	if b.size() < 30 or b.slice(0, 16) != PackedByteArray(ASF_HEADER):
		return 0
	var count := b.decode_u32(24)
	var pos := 30
	for _i in count:
		if pos + 24 > b.size():
			return 0
		var size := b.decode_u64(pos + 16)
		if b.slice(pos, pos + 16) == PackedByteArray(ASF_FILE_PROPERTIES):
			if pos + 24 + 56 > b.size():
				return 0
			var play_100ns := b.decode_u64(pos + 24 + 40)
			var preroll_ms := b.decode_u64(pos + 24 + 56)
			return maxi(int(play_100ns / 10000) - int(preroll_ms), 0)
		if size < 24:
			return 0
		pos += size
	return 0


## Width and height of the first video stream of an ASF file, or (0, 0).
static func asf_video_size(path: String) -> Vector2i:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return Vector2i.ZERO
	var b := f.get_buffer(ASF_READ)
	if b.size() < 30 or b.slice(0, 16) != PackedByteArray(ASF_HEADER):
		return Vector2i.ZERO
	var pos := 30
	for _i in b.decode_u32(24):
		if pos + 24 > b.size():
			return Vector2i.ZERO
		var size := b.decode_u64(pos + 16)
		if b.slice(pos, pos + 16) == PackedByteArray(ASF_STREAM_PROPERTIES) and pos + 24 + 62 <= b.size() \
				and b.slice(pos + 24, pos + 40) == PackedByteArray(ASF_VIDEO_STREAM):
			return Vector2i(b.decode_u32(pos + 24 + 54), b.decode_u32(pos + 24 + 58))
		if size < 24:
			return Vector2i.ZERO
		pos += size
	return Vector2i.ZERO


## Play time and picture size of an MP4 (ISO base media) file, read from its movie header alone:
## {ms, w, h}, or {} when the boxes are not as expected. A box is a 32-bit size and a four-letter name; the
## movie box holds the movie header (time scale, duration) and a track header per track (picture size).
static func mp4_info(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	f.big_endian = true
	var moov := _mp4_find(f, 0, f.get_length(), "moov")
	if moov.is_empty():
		return {}
	var header := _mp4_find(f, moov.body, moov.end, "mvhd")
	if header.is_empty():
		return {}
	f.seek(header.body)
	var version := f.get_8()
	f.seek(header.body + 4 + (16 if version == 1 else 8))
	var scale := f.get_32()
	var duration := f.get_64() if version == 1 else f.get_32()
	var size := Vector2i.ZERO
	var at: int = moov.body
	while at < moov.end:
		var track := _mp4_find(f, at, moov.end, "trak")
		if track.is_empty():
			break
		var tkhd := _mp4_find(f, track.body, track.end, "tkhd")
		if not tkhd.is_empty():
			f.seek(tkhd.end - 8)
			var w := f.get_32() >> 16
			var h := f.get_32() >> 16
			if w > 0 and h > 0:
				size = Vector2i(w, h)
				break
		at = track.end
	if scale <= 0 or duration <= 0 or size.x <= 0:
		return {}
	return {"ms": int(duration * 1000 / scale), "w": size.x, "h": size.y}


## The first box named `name` between two offsets: {body, end}, or {}.
static func _mp4_find(f: FileAccess, from: int, to: int, name: String) -> Dictionary:
	var at := from
	while at + 8 <= to:
		f.seek(at)
		var size := f.get_32()
		var kind := f.get_buffer(4).get_string_from_ascii()
		var body := at + 8
		if size == 1:
			size = f.get_64()
			body = at + 16
		elif size == 0:
			size = to - at
		if size < 8:
			return {}
		if kind == name:
			return {"body": body, "end": mini(at + size, to)}
		at += size
	return {}
