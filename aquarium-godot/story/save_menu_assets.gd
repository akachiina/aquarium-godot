extends RefCounted
## Immutable-by-convention data shared by the story and overlay slot menus.

const Pages := preload("res://presentation/sprite_pages.gd")
const Cards := preload("res://story/story_save_cards.gd")
const Settings := preload("res://config/settings.gd")

var root: String
var language: String
var settings: Settings
var font: Font
var cards: Cards
var rows: Array
var background: Array[Texture2D]
var tabs: Pages
var footer: Pages
var new_icon: Pages
var confirmation: Pages
