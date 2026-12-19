extends RefCounted
## The installer's own pictures, sounds and fonts, read from installation/original_art/ (list and origins
## in its ORIGINS.md) and installation/fonts/. Nothing here needs the game: the installer runs before it
## exists. Files are read as bytes, not through the editor's import, so a fresh clone and a script run behave
## the same. Keep the files marked "Keep File" in the importer so exports also contain those bytes.
## Everything is cached until release(), which the installer calls when it leaves.

const DIR := "res://installation/original_art/"
const FONTS := "res://installation/fonts/"

static var _textures := {}
static var _fonts := {}

## lang.png, as CONFIG uses it: pink row = chosen, white row = the other; columns: 日本語, English. Each
## rectangle has the pill 9 px inside it.
const LANG_RECTS := {"jp_chosen": Rect2i(1, 3, 419, 92), "en_chosen": Rect2i(419, 3, 419, 92),
	"jp_other": Rect2i(1, 94, 419, 92), "en_other": Rect2i(419, 94, 419, 92)}


## False in a clone that lacks the original art: components then draw their plain fallback.
static func available() -> bool:
	return FileAccess.file_exists(DIR + "pill_big.png")


static func texture(name: String) -> ImageTexture:
	if not _textures.has(name):
		var path := DIR + name + ".png"
		var image := Image.new() # from bytes: no editor import needed, and no "will not work on export" warning
		var loaded := image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else ERR_FILE_NOT_FOUND
		_textures[name] = ImageTexture.create_from_image(image) if loaded == OK else null
	return _textures[name]


## One cell of a sheet cut into `count` equal parts (stacked when `vertical`), or null without the art.
static func cell(name: String, index: int, count: int, vertical := true) -> AtlasTexture:
	var sheet := texture(name)
	if sheet == null:
		return null
	var part := AtlasTexture.new()
	part.atlas = sheet
	var size := Vector2(sheet.get_width(), sheet.get_height() / float(count)) if vertical \
		else Vector2(sheet.get_width() / float(count), sheet.get_height())
	part.region = Rect2(Vector2(0, size.y * index) if vertical else Vector2(size.x * index, 0), size)
	return part


static func region(name: String, rect: Rect2i) -> AtlasTexture:
	var sheet := texture(name)
	if sheet == null:
		return null
	var part := AtlasTexture.new()
	part.atlas = sheet
	part.region = Rect2(rect)
	return part


static func sound(name: String) -> AudioStream:
	var path := DIR + name + ".ogg"
	return AudioStreamOggVorbis.load_from_file(path) if FileAccess.file_exists(path) else null


static func font(file: String) -> FontFile:
	if not _fonts.has(file):
		var font := FontFile.new()
		font.data = FileAccess.get_file_as_bytes(FONTS + file)
		font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		font.generate_mipmaps = true
		_fonts[file] = font
	return _fonts[file]


static func release() -> void:
	_textures.clear()
	_fonts.clear()
