extends RefCounted
## The installer's look, measured on the original CONFIG page (system/configbase.png and
## system*/configmenu01.png, drawn at y + 94): one white sheet on the waves, headings in pink with an anchor
## bullet and a pale rule, row labels in near black. Type: Fredoka for Latin display text (screen title,
## English headings, captions) and Gen Jyuu Gothic, the family the game itself installs, for everything else.
## The original's English labels are a condensed cut of it: ConfigText draws Latin text at 0.8 width.

const Art := preload("res://installation/ui/installer_art.gd")

const INK := Color("282828")        # CONFIG row labels
const PINK := Color("F587AA")       # headings and the pills' pink
const HAIRLINE := Color("FAC3D5")   # the 2 px rule under a heading
const MUTED := Color("5E5E5E")      # secondary text on white (6.5:1)
const STATUS := Color("1C6496")     # a good folder, progress (6.2:1 on white)
const ERROR := Color("B3245A")      # what is wrong (6.0:1 on white)
const LEGAL := Color("0F4C75")      # legal lines on the pale waves (≥ 6:1 on #BBE1F5)
const TITLE := Color.WHITE

const SHEET := Rect2(24, 94, 1872, 924) # x 24..1895, y 94..1017 at 1920x1080
const SHEET_RADIUS := 21
const BAND_A := Color("99D2F1")       # the waves, from the original LOAD menu
const BAND_B := Color("BBE1F5")

static var _fonts := {}


## Drops the fonts and pictures (leaving the installer, tests that check for leaks).
static func release() -> void:
	_fonts.clear()
	Art.release()


static func display(weight := 600) -> Font:
	var key := "display%d" % weight
	if not _fonts.has(key):
		var variation := FontVariation.new()
		variation.base_font = Art.font("Fredoka.ttf")
		var server := TextServerManager.get_primary_interface()
		variation.variation_opentype = {server.name_to_tag("wght"): weight}
		variation.fallbacks = [Art.font("GenJyuuGothic-P-Heavy.ttf")]
		_fonts[key] = variation
	return _fonts[key]


static func text(heavy := false) -> Font:
	return Art.font("GenJyuuGothic-P-Heavy.ttf" if heavy else "GenJyuuGothic-P-Bold.ttf")


## The face of running text, both languages: Gen Jyuu P-Bold, the proportional cut of the family the game
## installs (its Monospace cut spaces kana punctuation and Latin letters as a fixed grid, which read worse).
static func face(_jp: bool) -> Font:
	return text()


## Horizontal scale of a style's text: none. (The original's English labels are pictures in a condensed face;
## squeezing Gen Jyuu to imitate them looked worse than the family's own proportions, so it is not done.)
static func width_of(_name: String, _language: String) -> float:
	return 1.0


## Text styles: {font, size, color}, by name, for a language. ConfigText and PillButton read these.
static func style(name: String, language: String) -> Dictionary:
	var jp := language == "jp"
	match name:
		"title": # INSTALL MENU, as CONFIG / LOAD MENU: English in both languages
			return {"font": display(700), "size": 58, "color": TITLE}
		"heading":
			return {"font": text(true) if jp else display(600), "size": 50 if jp else 54, "color": PINK}
		"dialog": # the confirmation window's question ("Save game?")
			return {"font": text(true) if jp else display(600), "size": 44 if jp else 50, "color": PINK}
		"percent":
			return {"font": display(600), "size": 34, "color": PINK}
		"caption": # the small English words after a Japanese heading
			return {"font": display(600), "size": 24, "color": PINK}
		"label":
			return {"font": face(jp), "size": 30, "color": INK}
		"body":
			return {"font": face(jp), "size": 31 if not jp else 28, "color": INK}
		"lead": # the welcome line: the title face, lighter than a heading, so it reads as a sentence
			return {"font": text() if jp else display(500), "size": 34 if jp else 36, "color": INK}
		"value":
			return {"font": face(jp), "size": 30, "color": INK}
		"path":
			return {"font": face(jp), "size": 30, "color": INK}
		"status":
			return {"font": face(jp), "size": 26, "color": STATUS}
		"error":
			return {"font": face(jp), "size": 26, "color": ERROR}
		"muted":
			return {"font": face(jp), "size": 26, "color": MUTED}
		"legal":
			return {"font": face(jp), "size": 22, "color": LEGAL}
		"big": # the large pill (Install): rounded display letters, as YES / NO
			return {"font": text(true) if jp else display(700), "size": 40 if jp else 48, "color": Color.WHITE}
		"small": # the smaller grey / pink pills inside the sheet
			return {"font": face(jp), "size": 28, "color": Color.WHITE}
		"light": # white pills with pink letters, off the sheet (Skip)
			return {"font": face(jp), "size": 24, "color": PINK, "focus_color": Color.WHITE}
		"system": # the system bar tab (EXIT)
			return {"font": face(jp), "size": 26, "color": PINK}
	return {"font": face(jp), "size": 26, "color": INK}
