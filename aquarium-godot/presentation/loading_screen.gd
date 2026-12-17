extends Control
## The original's NOW LOADING screen (system/loading.spm): a full backdrop and a turning figure of
## 42 pictures, two engine frames each. The port shows it while the game really loads at start-up.

const ImageSource := preload("res://presentation/image_source.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const SCREEN := Vector2(1920, 1080)

var _pages: Pages
var _age := 0.0 # engine frames


func setup(root: String) -> bool:
	name = "LoadingScreen"
	_pages = Pages.new()
	if not _pages.open(root.path_join("system/loading.spm")):
		return false
	# Kept by this screen only, so that they are freed with it.
	for image_name: String in _pages.image_names():
		var image := ImageSource.image("system/" + image_name.to_lower())
		if image == null:
			return false
		_pages.set_texture(image_name, ImageTexture.create_from_image(image))
	return true


func page_at(age: float) -> int:
	return _pages.page_at(0, age)


func _process(delta: float) -> void:
	_age += delta * 60.0
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	_pages.draw_page(self, page_at(_age), Vector2.ZERO, 1.0)
