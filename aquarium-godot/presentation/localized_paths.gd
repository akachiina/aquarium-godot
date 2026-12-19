extends RefCounted
## One rule for choosing original language assets across every screen.

# The first SelectMenu in both aqu_01_01 and append sends option 1 to the English script.
const OPENING_CODES := ["jp", "en"]
const OPENING_LABELS := ["日本語", "English"]

const ImageSource := preload("res://presentation/image_source.gd")
const ENGLISH_TABLE_DIR := "config-en"
const BASE_TABLE_DIR := "config"
const ENGLISH_IMAGE_DIR := "system-en"
const BASE_IMAGE_DIR := "system"


static func is_english(root: String, language: String) -> bool:
	return language == "en" and DirAccess.dir_exists_absolute(root.path_join(ENGLISH_TABLE_DIR))


static func table(root: String, language: String, name: String) -> String:
	var english := root.path_join(ENGLISH_TABLE_DIR).path_join(name)
	if is_english(root, language) and FileAccess.file_exists(english):
		return english
	return root.path_join(BASE_TABLE_DIR).path_join(name)


static func table_dir(root: String, language: String) -> String:
	return ENGLISH_TABLE_DIR if is_english(root, language) else BASE_TABLE_DIR


## The logical name (see image_source.gd) of an interface picture in `language`.
static func image(root: String, language: String, filename: String) -> String:
	var english := ENGLISH_IMAGE_DIR.path_join(filename.to_lower())
	if is_english(root, language) and ImageSource.has(english):
		return english
	return BASE_IMAGE_DIR.path_join(filename.to_lower())


static func script(root: String, language: String, id: String) -> String:
	var english := root.path_join("script").path_join(id + "_en.bin")
	if is_english(root, language) and FileAccess.file_exists(english):
		return english
	return root.path_join("script").path_join(id + ".bin")
