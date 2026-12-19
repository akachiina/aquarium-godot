extends RefCounted
## A scripted sound names a sample, not the archive that supplied it. Its playback bus
## still belongs to the command. Prefer its usual archive when both contain the name.


static func load_sample(root: String, name: String, voice := false) -> AudioStream:
	for folder: String in (["voice", "se"] if voice else ["se", "voice"]):
		var path := root.path_join(folder).path_join(name.to_lower())
		if FileAccess.file_exists(path + ".ogg"):
			return AudioStreamOggVorbis.load_from_file(path + ".ogg")
		if FileAccess.file_exists(path + ".wav"):
			var bytes := FileAccess.get_file_as_bytes(path + ".wav")
			_pad_wave(bytes)
			return AudioStreamWAV.load_from_buffer(bytes)
	return null


## Some original PCM files end immediately after an odd data chunk. Supply its alignment
## byte in memory, without touching the installed file, its sample count or malformed chunks.
static func _pad_wave(bytes: PackedByteArray) -> void:
	var size := bytes.size()
	if size % 2 == 0 or size < 20 or bytes.slice(0, 4) != "RIFF".to_ascii_buffer() \
			or bytes.decode_u32(4) != size - 8 or bytes.slice(8, 12) != "WAVE".to_ascii_buffer():
		return
	var offset := 12
	while offset + 8 <= size:
		var length := bytes.decode_u32(offset + 4)
		var end := offset + 8 + length
		if end == size and length % 2 == 1 and bytes.slice(offset, offset + 4) == "data".to_ascii_buffer():
			bytes.append(0)
			bytes.encode_u32(4, bytes.size() - 8)
			return
		offset = end + length % 2
