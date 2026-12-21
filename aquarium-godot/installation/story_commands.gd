extends RefCounted
## Turns each native call of a story into a presentation cue. Script functions never reach this table:
## the importer evaluates them. Anything unknown stops the story.

const GraphData := preload("res://story/story_graph_data.gd")
const MESSAGE := 0x7F
const PLAY_MOVIE := 0x3 # without the bundled VLC decoder it has no cue, and is noted as a gap
const ADD_MESSAGE := 0x82 # AddMessage(text): more text for the message that is up (FUN_0064a6b0)
const CAMERA_X := 0x11C
const CAMERA_Y := 0x11D
const SELECT_SCREEN := 0x203 # later picture commands work on that plane; 0 is the visible one
# CVisual::Draw switches on the low word, not independent flags.
const WARM := 3
const GRAYSCALE := 4
const VISUAL_MODES := [0, WARM, GRAYSCALE, 100] # the authored SetVisual modes; 100 takes the default branch
const PLAIN_FLAG := 0x40000 # a high-word attribute, with no effect on the color mode
const LAYER_FLAGS := 1033 # the only combination the opening draws
const CAPTURE_FLAGS := 10264 # a layer holding a copy of the screen, which is then faded away
const CAPTURE_ROW := 805
const MOVIE_FLAGS := {"nmv": [1033], "video": [1033, 1024, 9]} # the combinations the scripts use
const PICTURE_CUES := ["background", "visual_flash", "zoom", "pan", "layer", "icon", "move", "scale", "rotate", "alpha", "sway", "raster", "drift", "mirror",
	"jitter", "pulse", "wipe", "screen_zoom", "blur", "group", "group_set", "group_fade", "group_remove",
	"stand", "stand_erase", "stand_move", "stand_scale", "stand_sway", "stand_shake", "stand_wait"]
## What a plane other than the viewer's (0) takes: its own pictures, sprites and objects. Camera-like
## cues (zoom, shake, wipe) are not known on one and still stop the story.
const PLANE_CUES := ["background", "pan", "layer", "icon", "move", "scale", "rotate", "alpha", "sway", "raster", "drift", "mirror", "object", "remove",
	"group", "group_set", "group_fade", "group_remove", "plane_move", "stand", "stand_erase", "stand_move", "stand_scale", "stand_sway", "stand_shake", "stand_wait"]
const MASK_FLAG := 8192 # SetObject on a plane: the picture's alpha shows the plane through it
const OBJECT_FLAGS := [1 | 8 | 16 | 2048, 8192 | 8 | 16 | 2048, 8 | 1, 1] # the plane patterns use the first two; 8 | 1 is a plain picture
## movie_info.gd's scan of the installed movies, set by the importer before it converts a story.
static var movies := {}

# Remaining fidelity questions about marks the port interprets.
const TEXT_GAPS := {
	"@t": "voice-directed reveal and expression timing; synchronization at nondefault voice speed is not verified",
}

# A call is shown (a cue), has no effect for a stated reason, is a noted gap that does not stop the
# story, or is unknown, which stops it. Nothing else.
const NO_EFFECT := {
	0x8A: "EnableSkip/DisableSkip (FUN_0064abc0/bf0) set スキップ無効, which stops a skip while it is not 0 (0x5a74b0, 0x5aabde); the title sets it before the story, yet Ctrl skips right after START on the original, so it does not survive into the story; the scripts' other use only clears it before returning to the title",
	CAMERA_X: "reads the camera; its value is consumed by the pan that follows",
	CAMERA_Y: "reads the camera; its value is consumed by the pan that follows",
	0xE7: "waits for the screen's fade or crossfade (FUN_006479b0); every scripted use follows one that already waits",
	0xA7: "waits for the picture's fade (FUN_0065e010); its only use follows a FadeOut that already waits",
	0xAC: "reads the picture's zoom centre for 0x9B; the port zooms about the image centre, as recorded",
	0xAD: "reads the picture's zoom centre for 0x9B; the port zooms about the image centre, as recorded",
	0x151: "asks which sprite a place holds; answered by the importer",
	0x153: "asks where a sprite is going; answered by the importer",
	0x154: "asks where a sprite is going; answered by the importer",
	0x155: "asks where a sprite is; answered by the importer",
	0x156: "asks where a sprite is; answered by the importer",
	0x157: "asks a place's coordinates; answered by the importer",
	0x158: "asks a place's coordinates; answered by the importer",
	0x159: "asks a sprite's offset; answered by the importer",
	0x15A: "asks a sprite's offset; answered by the importer",
	0x15F: "asks whether a standing sprite exists; answered by the importer",
	0x1DB: "asks whether a picture object exists; answered by the importer",
	0x1DC: "asks for a free picture object id; answered by the importer",
	0x1FE: "asks whether an effect object exists; answered by the importer",
	0x1FF: "asks for a free effect object id; answered by the importer",
	0x66: "writes the scripts' own value map, which only scripts read; followed by the importer",
	0x67: "reads the scripts' own value map; answered by the importer",
	0x69: "reads a system variable; the importer answers only the named preferences",
	0x209: "reads the selected plane; answered by the importer",
	0x5E: "reads the event number only to mark it as seen",
	0x5D: "sets the event number 0x5E answers with (FUN_00643650 also keeps two counters of the original that nothing here reads)",
}
const Samples := preload("res://presentation/story_sample.gd")
static var sound_root := "": # cached durations belong to one installation
	set(value):
		if sound_root != value:
			sound_root = value
			_sound_lengths.clear()
static var _sound_lengths := {}
const SET_VISUAL := 0x98
const BGM_UNLOCKERS := [0x20B, 0x20C, 0x20F] # BGMPlay, BGMFadePlay, BGMSyncCrossFade
const AUTOSAVE := 0x23 # AutoSave(0): FUN_00655a70 only raises a flag, the frame saves once a message is up
const CANCEL_NEXT_JUMP := 0x93 # CancelNextJump(reason): stops "jump to next choice" here
const PROGRESS_KINDS := {0x68: "system", 0x6A: "cg", 0x6C: "bgm", 0x70: "event"}
const GAPS := {
	0x29: "return-to-previous-choice status text (FUN_00655cf0 and FUN_005a8a90); display timing not verified",
	0x99: "FUN_0065d4e0 clears the selected plane background and fill; the story immediately replaces it, except in replay cleanup not reached by the port",
	0x1F6: "object group speed (MoveSpeedObjectGroup): no script uses it",
	0x1FD: "object group rotation link: no script uses it",
}


## Frame count the engine derives from a script duration, at 60 updates per second (FUN_005c7b30).
## The high half of a duration is not time but the easing curve.
## The length in engine frames of an effect of se/, 0 when the file cannot be read (the installed game's).
static func sound_frames(name: String) -> int:
	if sound_root.is_empty():
		return 0
	if not _sound_lengths.has(name):
		var stream := Samples.load_sample(sound_root, name)
		_sound_lengths[name] = ceili(stream.get_length() * 60.0) if stream != null else 0
	return _sound_lengths[name]


## The progress cue a call makes by itself, apart from what it shows or plays: {} when it makes none. The flag is
## written even when the picture is not drawn (a next-jump), so the story records it from the step.
static func implicit_unlock(target: int, args: Array) -> Dictionary:
	if target == SET_VISUAL and args.size() == 5 and args[0] is int and args[0] >= 0:
		return {"c": "progress", "kind": "cg", "index": args[0], "value": 1}
	if target in BGM_UNLOCKERS and not args.is_empty() and args[0] is int and args[0] >= 0:
		return {"c": "progress", "kind": "bgm", "index": args[0], "value": 1}
	return {}


static func frames(value: int) -> int:
	return 1 if value == 1 else (value & 0xFFFF) * 3 / 5


## Returns a cue, an empty dictionary for a call without a cue (NO_EFFECT or GAPS), or null when
## the story must stop here. `catalog` is stand_catalog.gd's, needed to show a standing sprite.
static func cue(target: int, args: Array, catalog := {}) -> Variant:
	if NO_EFFECT.has(target) or GAPS.has(target):
		return {}
	if target == 0x1BA and _ints(args, [0, 1]) and args[1] == 0:
		return {"c": "wait_shake", "id": args[0]} # WaitShakeObject (FUN_00652a30): the script holds until the shake ends
	if target == 0x1C0 and _ints(args, [0, 1]) and args[1] == 0:
		# WaitFadeObject (FUN_00652c10): with 0 the script itself holds until the object's fade is done (wait
		# mode 0x12, the shape of WaitMoveObject's 0x11); with anything else it only holds the object's queue.
		return {"c": "wait_fade", "id": args[0]}
	match target:
		0x170, 0x171:
			# The authored calls operate on every character; don't silently reinterpret a
			# future request for an individual character as a global change.
			if args == [-1, 99999, 99999, 99999, 99999, 99999, 99999, 99999]:
				return {"c": "portraits", "hidden": target == 0x171}
		0x1F1: # id, file, first and last pattern of the file, flag (FUN_00654180)
			if args.size() == 5 and args[1] is String and _ints(args, [0, 2, 3, 4]):
				return {"c": "group", "id": args[0], "name": str(args[1]).to_lower(), "from": args[2], "to": args[3]}
		0x1F2:
			if _ints(args, [0]):
				return {"c": "group_remove", "id": args[0]}
		0x1F3: # id, shortest and longest time between two marks
			if _ints(args, [0, 1, 2]):
				return {"c": "group_set", "id": args[0], "field": "interval", "values": [frames(args[1]), frames(args[2])]}
		0x1F4, 0x1F5: # id, left, top, right, bottom: where marks live, and where they are born
			if args.size() == 5 and _ints(args, [0]) and _camera(args[1], "x") and _camera(args[2], "y") \
					and _camera(args[3], "x") and _camera(args[4], "y"):
				return {"c": "group_set", "id": args[0], "field": "clip" if target == 0x1F4 else "area",
					"values": args.slice(1)}
		0x1F7, 0x1F8: # velocity (speed and angle ranges) and zoom ranges, in percent
			if args.size() == 5 and _ints(args, [0, 1, 2, 3, 4]):
				return {"c": "group_set", "id": args[0], "field": "velocity" if target == 0x1F7 else "zoom",
					"values": args.slice(1)}
		0x1F9, 0x1FA: # angle in degrees, spin in hundredths of a degree per frame
			if _ints(args, [0, 1, 2]):
				return {"c": "group_set", "id": args[0], "field": "angle" if target == 0x1F9 else "spin",
					"values": args.slice(1)}
		0x1FB: # id, direction, size, half a swing: the sprites' own shake
			if _ints(args, [0, 1, 2, 3]):
				return {"c": "group_set", "id": args[0], "field": "shake", "values": [args[1], args[2], frames(args[3])]}
		0x1FC: # id, time, draw mode, alpha in percent, wait
			# The rain's mode 3 uses ordinary texture and group alpha. Mode 6 adds an additive pass;
			# no story scene uses it.
			if _ints(args, [0, 1, 2, 3, 4]):
				return {"c": "group_fade", "id": args[0], "frames": frames(args[1]), "alpha": args[3], "wait": args[4] != 0}
		0xFF: # BlurZoom(duration, n, zoom, wait), FUN_006430b0 -> FUN_005a1ff0: the screen's afterimage; n = 0 is off
			if _ints(args, [0, 1, 2, 3]) and args[1] >= 0:
				return {"c": "blur", "frames": frames(args[0]), "level": 256 / (args[1] + 1), "zoom": args[2], "wait": args[3] != 0}
		0x78:
			return {"c": "window", "open": true}
		0x79:
			return {"c": "window", "open": false}
		0x5: # duration, mode: with mode 0 a click ends the wait (FUN_00628550)
			if _ints(args, [0, 1]):
				var wait := {"c": "wait", "frames": frames(args[0])}
				if args[1] == 0:
					wait["click"] = true
				return wait
		0xB4:
			if _ints(args, [0, 1]):
				return {"c": "crossfade", "frames": frames(args[0]), "wait": args[1] == 0}
		# RuleCrossFade (FUN_00646c20): a CRuleCrossFade, which is a CCrossFade whose constructor (FUN_006cf790) loads
		# RuleNN.fil with the same three flags as the rule fades (bits 16-18). The new picture comes in through the
		# rule, over the old one; the pacing is the rule wipe's (fitted on rule fades, not recorded on a cross fade).
		0xDC: # duration, rule (low half; the high half are the flags), wait
			if _ints(args, [0, 1, 2]) and args[1] >> 16 in range(8):
				var cross := {"c": "crossfade", "mask": (args[1] & 0xFFFF) + 1, "frames": frames(args[0]), "wait": args[2] == 0}
				if args[1] & 65536:
					cross["flip_x"] = true
				if args[1] & 131072:
					cross["flip_y"] = true
				if args[1] & 262144:
					cross["invert"] = true
				return cross
		0xAF:
			if _ints(args, [0, 1]):
				return {"c": "fade", "to": 100, "frames": frames(args[0]), "wait": args[1] == 0}
		0xE9: # Flash(duration, intensity %, wait): a white cover that rises to the intensity (FUN_00642940)
			if _ints(args, [0, 1, 2]):
				return {"c": "filter_flash", "to": clampi(args[1], 0, 100), "frames": frames(args[0]), "wait": args[2] != 0}
		# CFade uses black for FadeIn (FUN_00643b80) and white for FlashIn (FUN_00643c90).
		# FlashIn also starts from white without a preceding FlashOut (aqu_01_01:0032).
		0xAE, 0xB0:
			if _ints(args, [0, 1]):
				var reveal := {"c": "fade", "to": 0, "frames": frames(args[0]), "wait": args[1] == 0}
				if target == 0xB0:
					reveal["white"] = true
				return reveal
		# MosaicFlashIn (FUN_00645260): reveal the picture from white as its reduced grid returns to full size.
		0xC5:
			if _ints(args, [0, 1]):
				return {"c": "mosaic_reveal", "frames": frames(args[0]), "wait": args[1] == 0}
		# MosaicFlashOut is only in the command tutorial; keep the white cover approximation for it.
		0xC6:
			if _ints(args, [0, 1]):
				return {"c": "flash", "to": 100, "frames": frames(args[0]), "wait": args[1] == 0}
		0xB1: # FlashOut: like FadeOut but towards white (the handler stores 0xFFFFFF); drawn as the Flash cover
			if _ints(args, [0, 1]):
				return {"c": "flash", "to": 100, "frames": frames(args[0]), "wait": args[1] == 0}
		# Fades through system/RuleNN.fil (CRuleFade): NN is one past the low half of the second
		# argument. The high half is a drawing flag; only the pairs the scripts use are known.
		# Bits 16-18 of the second argument are three flags the CRuleFade constructor (FUN_006cfbe0) hands to the
		# loader of the rule picture (FUN_007caa00 -> FUN_007ca820): bit 16 reads each row backwards (mirror in x),
		# bit 17 reads the rows from the bottom (mirror in y), bit 18 stores 255 - value (inverted). Closing modes
		# (covers, mode 1 and 3) flip bit 18 themselves; the stage's `close` (the same wipe run backwards) is that.
		# Seen on the original: RuleFadeIn with bit 16 on rule01 (mirror-symmetric) matches the plain picture.
		# 0xDA/0xDB are the same through white: their handlers differ from 0xD8/0xD9 only in the first argument
		# of the CRuleFade constructor (1 against 0). That it means the colour is inferred, not measured.
		0xD8, 0xDA, 0xD9, 0xDB:
			if _ints(args, [0, 1, 2]) and args[1] >> 16 in range(8):
				var wipe := {"c": "wipe", "rule": (args[1] & 0xFFFF) + 1, "frames": frames(args[0]), "wait": args[2] == 0}
				if target == 0xD9 or target == 0xDB:
					wipe["close"] = true
				if args[1] & 65536:
					wipe["flip_x"] = true
				if args[1] & 131072:
					wipe["flip_y"] = true
				if args[1] & 262144:
					wipe["invert"] = true
				if target == 0xDA or target == 0xDB:
					wipe["white"] = true
				return wipe
		0xFA: # duration, zoom x, zoom y, centre, wait: scales the whole picture
			if args.size() == 6 and _ints(args, [0, 1, 2, 3, 4, 5]) and args[1] == args[2] \
					and args[3] == 960 and args[4] == 540:
				return {"c": "screen_zoom", "zoom": args[1], "frames": frames(args[0]), "wait": args[5] != 0}
		0x100:
			if args.size() == 4 and args[0] is int and args[3] is int and _camera(args[1], "x") and _camera(args[2], "y"):
				return {"c": "pan", "frames": frames(args[0]), "ease": args[0] >> 16, "x": args[1], "y": args[2],
					"wait": args[3] != 0}
		0xF0:
			if _ints(args, [0, 1, 2, 3]):
				return {"c": "shake", "frames": frames(args[0]), "strength": args[2], "period": frames(maxi(args[3], 1))}
		0x98: # row, draw mode and flags, tint r g b: a new picture, unzoomed at the origin
			if _ints(args, [0, 1, 2, 3, 4]) and args[0] >= 0 and args[1] & ~(PLAIN_FLAG | 0xFFFF) == 0 \
					and (args[1] & 0xFFFF) in VISUAL_MODES and args.slice(2) == [100, 100, 100]:
				var mode: int = args[1] & 0xFFFF
				var background := {"c": "background", "row": args[0], "x": 0, "y": 0, "zoom": 100,
					"gray": mode in [GRAYSCALE, WARM]}
				if mode == WARM:
					background["warm"] = true # native warm luma shader, at the authored strength of 100
				return background
		0x9B: # duration, scale x, scale y, centre x, centre y, flag
			if args.size() == 6 and _ints(args, [0, 1, 2]) and args[0] == 0 and args[1] == args[2]:
				return {"c": "zoom", "zoom": args[1]}
		0x17D:
			# The object renderer uses the same mode selector as SetVisual, after the layer flags.
			if _ints(args, [0, 1, 2, 3, 5]) and args[4] == LAYER_FLAGS and args[5] in [0, WARM | PLAIN_FLAG] \
					and args.slice(6) == [100, 100, 100]:
				var layer := {"c": "layer", "id": args[0], "row": args[1], "x": args[2], "y": args[3]}
				if (args[5] & 0xFFFF) == WARM:
					layer["warm"] = true
				return layer
		0x175: # id, file, page, x, y, flag
			if args.size() == 6 and args[1] is String and _ints(args, [0, 2]) and _camera(args[3], "x") \
					and _camera(args[4], "y"):
				var icon := {"c": "icon", "id": args[0], "name": str(args[1]).to_lower(), "page": args[2],
					"x": args[3], "y": args[4]}
				# The ship cast (0) and screen-fixed animated illustrations (9) are
				# visible on creation. A scripted alpha change can still override this.
				if args[5] in [0, 9]:
					icon["visible_on_create"] = true
				# Flag bit 8 (the 24 scripted uses of 8 | 1, like the pictures and movies that carry it) pins the
				# object to the screen; the marks of the emotion macros (flag 1) follow the camera's world.
				if args[5] is int and args[5] & 8 != 0:
					icon["screen"] = true
				return icon
		0x176: # id, file, sequence, entry of it, x, y, flag: one fixed picture of a sequence (FUN_0064cc60)
			if args.size() == 7 and args[1] is String and _ints(args, [0, 2, 3, 6]) and args[6] == 1 \
					and _camera(args[4], "x") and _camera(args[5], "y"):
				return {"c": "icon", "id": args[0], "name": str(args[1]).to_lower(), "page": args[2],
					"cell": args[3], "x": args[4], "y": args[5]}
		0x174: # id, file, x, y, flags, 0, 100, 100, 100: a picture file as an object (FUN_0064c690 family)
			if args.size() == 9 and args[1] is String and _ints(args, [0, 2, 3, 4, 5]) and args[4] in OBJECT_FLAGS \
					and args[5] == 0 and args.slice(6) == [100, 100, 100]:
				return {"c": "object", "id": args[0], "name": str(args[1]).to_lower(), "x": args[2], "y": args[3],
					"mask": args[4] & MASK_FLAG != 0}
		0x181:
			if _ints(args, [0]):
				return {"c": "remove", "id": args[0]}
		0x204: # plane: the engine frees an off-screen plane (FUN_0060d0c0)
			if _ints(args, [0]):
				return {} if args[0] == 0 else {"c": "plane_drop", "number": args[0]}
		0x207: # duration, x, y, wait: shifts what the selected plane shows (FUN_0060d7f0 -> FUN_005a2220)
			if _ints(args, [0, 1, 2, 3]):
				return {"c": "plane_move", "frames": frames(args[0]), "x": args[1], "y": args[2], "wait": args[3] != 0}
		# PlayMovie(file, volume, 0, 0, 0, r, g, b) (FUN_0065c020, which then waits for the end): a full-screen
		# video with sound, kept as object 10 (the scripts go on with WaitSEPlayObject(10) and DelObject). The volume
		# is p2 x a master setting (FUN_00627b70); with 0 as in ED.mp4 it is taken as the default. The colour is
		# what shows around the picture. Without the bundled VLC decoder nothing is shown and nothing waits.
		0x3:
			if args.size() == 8 and args[0] is String and _ints(args, [1, 2, 3, 4, 5, 6, 7]) \
					and ClassDB.class_exists("VLCMediaPlayer"):
				var clip: Dictionary = movies.get(str(args[0]).to_lower(), {})
				if not clip.is_empty() and clip.kind == "video":
					return {"c": "movie", "id": 10, "name": str(args[0]).to_lower(), "media": "video", "x": 0, "y": 0,
						"frames": ceili(clip.ms * 0.06), "w": clip.w, "h": clip.h, "scale": 100, "full": true,
						"volume": args[1] if args[1] > 0 else 100,
						"color": [clampi(args[5], 0, 255), clampi(args[6], 0, 255), clampi(args[7], 0, 255)],
						"wait": true}
			elif args.size() == 8 and not ClassDB.class_exists("VLCMediaPlayer"):
				return {}
		0x180: # id, file, x, y, flags: an NMV animation, a video or a picture (flags 8 or 9) object.
			if args.size() == 5 and _ints(args, [0, 2, 3, 4]) and args[1] is String:
				var info: Dictionary = movies.get(str(args[1]).to_lower(), {})
				if not info.is_empty() and args[4] in MOVIE_FLAGS[info.kind]:
					return {"c": "movie", "id": args[0], "name": str(args[1]).to_lower(), "media": info.kind,
						"x": args[2], "y": args[3], "frames": ceili(info.ms * 0.06), "w": info.w, "h": info.h,
						"scale": info.scale}
			if args.size() == 5 and _ints(args, [0, 2, 3, 4]) and args[1] is String and args[4] in [8, 9] \
					and str(args[1]).to_lower().ends_with(".png"):
				return {"c": "object", "id": args[0], "name": str(args[1]).to_lower(), "x": args[2], "y": args[3],
					"mask": false}
		# id, skippable: waits until the object's player has finished. Recorded on the original (aqu_01_03,
		# DisableInput held): a click 0.5 s in changes nothing, the transition lasts as long as untouched.
		0x1C5:
			if _ints(args, [0, 1]) and args[1] == 0:
				return {"c": "movie_wait", "id": args[0], "click": false}
		0x4B:
			return {"c": "input", "locked": true}
		0x4A:
			return {"c": "input", "locked": false}
		# Layer changes: the argument before the last queues them behind the running one.
		0x182:
			if args.size() == 6 and _ints(args, [0, 1, 4, 5]) and _camera(args[2], "x") and _camera(args[3], "y"):
				return {"c": "move", "id": args[0], "frames": frames(args[1]), "x": args[2], "y": args[3],
					"queue": args[4] != 0, "wait": args[5] != 0}
		0x187:
			if _ints(args, [0, 1, 2, 3, 4, 5]):
				return {"c": "scale", "id": args[0], "frames": frames(args[1]), "x": args[2], "y": args[3],
					"queue": args[4] != 0, "wait": args[5] != 0}
		0x188: # keeps swinging between two sizes, one round per duration
			if _ints(args, [0, 1, 2, 3, 4, 5, 6]):
				return {"c": "pulse", "id": args[0], "frames": frames(args[1]), "from_x": args[2], "from_y": args[3],
					"x": args[4], "y": args[5]}
		# RasterXObject(id, ramp, amplitude, frequency, speed, queued, wait), FUN_00650930: each line of the object is
		# moved sideways by a travelling sine wave.
		0x190:
			if _ints(args, [0, 1, 2, 3, 4, 5, 6]):
				return {"c": "raster", "id": args[0], "frames": frames(args[1]), "amplitude": args[2], "frequency": args[3],
					"speed": args[4], "queue": args[5] != 0, "wait": args[6] != 0}
		0x1A1: # id, flip across, flip down: the object's two mirror bits (FUN_00651c30). Which way each flips is inferred
			if _ints(args, [0, 1, 2]) and args[1] in [0, 1] and args[2] in [0, 1]:
				return {"c": "mirror", "id": args[0], "x": args[1] == 1, "y": args[2] == 1}
		0x189:
			if _ints(args, [0, 1, 2, 3, 4]):
				return {"c": "rotate", "id": args[0], "frames": frames(args[1]), "angle": args[2],
					"queue": args[3] != 0, "wait": args[4] != 0}
		0x18F: # id, total time (0 for ever), direction bits, size, half a swing, queued, wait
			if _ints(args, [0, 1, 2, 3, 4, 5, 6]):
				return {"c": "jitter", "id": args[0], "total": frames(args[1]), "direction": args[2],
					"size": args[3], "frames": frames(args[4]), "queue": args[5] != 0, "wait": args[6] != 0}
		0x198:
			if _ints(args, [0, 1, 3, 4, 5]):
				return {"c": "alpha", "id": args[0], "frames": frames(args[1]), "to": args[3],
					"queue": args[4] != 0, "wait": args[5] != 0}
		0x1AE: # FUN_00652670: 0 holds the script (wait mode 0x80000); nonzero holds only the object's queue.
			if _ints(args, [0, 1]):
				return {"c": "wait_object" if args[1] == 0 else "sync", "id": args[0]}
		0x1B0:
			if _ints(args, [0, 1]):
				return {"c": "sync", "id": args[0]}
		# The same for one property (0x1AE plus the engine's number for it). With 0 the script itself
		# would wait, which no scene read so far does.
		0x1B5, 0x1B6, 0x1C0:
			if _ints(args, [0, 1]) and args[1] != 0:
				return {"c": "sync", "id": args[0], "of": {0x1B5: "scale", 0x1B6: "rotate", 0x1C0: "alpha"}[target]}
		0x18B: # id, period, angles, queued: the sprites' sway (FUN_00696430)
			if _ints(args, [0, 1, 2, 3, 4]):
				return {"c": "sway", "id": args[0], "frames": frames(args[1]), "from_deg": args[2],
					"to_deg": args[3], "queue": args[4] != 0, "wait": false}
		# A velocity the layer takes up over the duration, in hundredths of a pixel per frame:
		0x184: # id, duration, x, y, queued, wait
			if _ints(args, [0, 1, 2, 3, 4, 5]):
				return {"c": "drift", "id": args[0], "frames": frames(args[1]), "x": args[2], "y": args[3],
					"queue": args[4] != 0, "wait": args[5] != 0}
		0x185: # id, duration, speed, angle in degrees, queued, wait
			if _ints(args, [0, 1, 2, 3, 4, 5]):
				# Whole numbers: a graph read back from JSON keeps no fractions.
				var velocity: Vector2 = Vector2.from_angle(deg_to_rad(args[3])) * args[2]
				return {"c": "drift", "id": args[0], "frames": frames(args[1]), "x": roundi(velocity.x),
					"y": roundi(velocity.y),
					"queue": args[4] != 0, "wait": args[5] != 0}
		# Wait mode 4: the engine holds while the current message is up. In a held line the importer
		# makes that the click; anywhere else it is read as "until the layers are still".
		0x84:
			return {"c": "wait_motion"}
		0x218:
			if args.size() == 6 and args[0] is String:
				var effect := {"c": "sound", "name": str(args[0]).to_lower()}
				if args[1] is int and args[1] != 100:
					effect["volume"] = args[1]
				if args[4] != 0:
					effect["wait"] = true
				var length := sound_frames(effect.name)
				if length > 0:
					effect["frames"] = length # WaitSE waits for it
				return effect
		# WaitSE(channel, flag) (FUN_00656f30): wait mode 0x400 until the effects started have ended; every script
		# call is (-1, 0). The channel and the flag are not distinguished: the port waits for all of them.
		0x220:
			if args == [-1, 0]:
				return {"c": "wait_sound"}
		# WaitVisual (FUN_0065df90): wait mode 0x100 until the picture's effect is done; here it ends a crossfade.
		0xA3:
			if args.is_empty():
				return {"c": "wait_screen"}
			# FlashVisual sets mode 0x20 on the current background, not the whole screen (FUN_0065db70).
		0x9F:
			if _ints(args, [0, 1, 2]):
				return {"c": "visual_flash", "to": clampi(args[1], 0, 100), "frames": frames(args[0]), "wait": args[2] != 0}
	# A one-shot voice uses the character's voice settings even if its sample is in se/.
		# The story only uses flag 0.
		0x225:
			if args.size() == 3 and args[0] is int and args[1] is String and args[2] == 0:
				return {"c": "voice", "name": str(args[1]).to_lower(), "character": args[0]}
		# CancelAutoMode (FUN_0064ad30) clears the auto flag: the screen leaves auto mode.
		0x91:
			return {"c": "cancel_auto"}
		# CancelSkipMode (FUN_0064ad50) clears the skip/auto mode bits: the screen leaves skip mode.
		0x92:
			return {"c": "cancel_skip"}
		0x21A:
			# SEFadePlay (FUN_006568e0 / CSe constructor): channel, sample, time, target and initial volume.
			# The shipped scripts use the same default pan, pitch and flags.
			if _ints(args, [0, 2, 3, 4]) and args.size() == 9 and args[1] is String:
				return {"c": "loop", "key": args[0], "name": str(args[1]).to_lower(),
					"frames": frames(args[2]), "volume": args[3], "from": args[4]}
		0x21B:
			if _ints(args, [0, 1]):
				return {"c": "loop_stop", "key": args[0], "frames": frames(args[1])}
		0x21F:
			if _ints(args, [0]):
				return {"c": "loop_stop", "key": args[0], "frames": 0}
		0x20B:
			# BGMPlay (FUN_00640aa0) passes the script's level to CBgm separately from the track's level.
			if _ints(args, [0]):
				var music := {"c": "music", "track": args[0]}
				if _ints(args, [1]) and args[1] > 0 and args[1] != 100:
					music["volume"] = args[1]
				return music
		# BGMFadePlay: track, duration, target and initial volume (CBgm FUN_006226d0).
		# The other parameters in these scripts are at their defaults.
		0x20C:
			if _ints(args, [0, 1, 2, 3, 4, 5, 6]):
				return {"c": "music", "track": args[0], "frames": frames(args[1]),
					"volume": args[2], "from": args[3]}
		0x20D:
			if _ints(args, [0]):
				return {"c": "music_stop", "frames": frames(args[0])}
		0x20E: # duration, level in percent
			if _ints(args, [0, 1]):
				return {"c": "music_volume", "frames": frames(args[0]), "volume": args[1]}
		0x215: # WaitBGM(-1, 0): until the music is over; a time limit is not used by any script
			if _ints(args, [0]) and args[0] <= 0:
				return {"c": "wait_music"}
		0x228:
			if _ints(args, [0]):
				return {"c": "voice_volume", "volume": args[0]}
		# ShowMenu / HideMenu (FUN_006496b0 / FUN_006496e0) set the engine variable メニュー表示 ("menu display") and
		# HideMenu closes the menu object that is open. Scripts hide it around the opening movie and the ending.
		0x16:
			return {"c": "menu", "on": true}
		0x17:
			return {"c": "menu", "on": false}
		# Standing sprites, by place (a row of standpos.dat). Durations carry the easing curve in
		# their high half.
		0x11E: # place, row, direction, duration, go on, colour mode, r, g, b
			var rows: Array = catalog.get("rows", [])
			var places: Array = catalog.get("places", [])
			# The engine ignores a place outside its table; one call in the story passes -1.
			if args.size() == 9 and args[0] is int and not places.is_empty() \
					and (args[0] < 0 or args[0] >= places.size()):
				return {}
			if args.size() == 9 and _ints(args, [0, 1, 2, 3, 4, 5, 6, 7, 8]) and args[1] >= 0 \
					and args[1] < rows.size() and args.slice(5) == [0, 100, 100, 100]:
				var row: Dictionary = rows[args[1]]
				return {"c": "stand", "place": args[0], "row": args[1], "character": row.character,
					"file": row.file, "page": row.page, "from": args[2] if args[2] >= 1 and args[2] <= 8 else 0,
					"frames": frames(args[3] & 0xFFFF), "ease": args[3] >> 16, "wait": args[4] == 0}
		0x120: # place or -1, direction, duration, go on
			if args.size() == 4 and _ints(args, [0, 1, 2, 3]):
				return {"c": "stand_erase", "place": args[0], "to": args[1] if args[1] >= 1 and args[1] <= 8 else 0,
					"frames": frames(args[2] & 0xFFFF), "ease": args[2] >> 16, "wait": args[3] == 0}
		0x125: # place, duration, offset x, offset y (99999 keeps), queued, wait
			if args.size() == 6 and _ints(args, [0, 1, 4, 5]) \
					and GraphData.stand_coordinate(args[2], "x") and GraphData.stand_coordinate(args[3], "y"):
				return {"c": "stand_move", "place": args[0], "x": _kept(args[2]), "y": _kept(args[3]),
					"frames": frames(args[1] & 0xFFFF), "ease": args[1] >> 16, "queued": args[4] != 0,
					"wait": args[5] != 0}
		0x128: # place, duration, width and height in percent, queued, wait
			if args.size() == 6 and _ints(args, [0, 1, 2, 3, 4, 5]):
				return {"c": "stand_scale", "place": args[0], "x": args[2], "y": args[3],
					"frames": frames(args[1] & 0xFFFF), "ease": args[1] >> 16, "queued": args[4] != 0,
					"wait": args[5] != 0}
		0x12C: # place, period, angles, queued
			if args.size() == 5 and _ints(args, [0, 1, 2, 3, 4]):
				return {"c": "stand_sway", "place": args[0], "frames": frames(args[1] & 0xFFFF),
					"from_deg": args[2], "to_deg": args[3], "queued": args[4] != 0}
		0x130: # place, total time (0 for ever), direction bits, size, half a swing, queued, wait
			if args.size() == 7 and _ints(args, [0, 1, 2, 3, 4, 5, 6]):
				return {"c": "stand_shake", "place": args[0], "total": frames(args[1]), "direction": args[2],
					"size": args[3], "frames": frames(args[4]), "queued": args[5] != 0, "wait": args[6] != 0}
		0x13F: # place or -1, finish at once instead of waiting
			if args.size() == 2 and _ints(args, [0, 1]):
				return {"c": "stand_wait", "place": args[0], "finish": args[1] != 0}
		0x57: # transfer to the next script
			return {"c": "end"}
		# The global progress natives (system, CG, BGM and event flags: index, value, save now; the trophy: index).
		# The values are written to story_progress.gd, never into a save slot.
		0x68, 0x6A, 0x6C, 0x70:
			if args.size() == 3 and _ints(args, [0, 1, 2]):
				return {"c": "progress", "kind": PROGRESS_KINDS[target], "index": args[0], "value": args[1]}
		0x24D:
			if args.size() == 1 and _ints(args, [0]):
				return {"c": "progress", "kind": "trophy", "index": args[0], "value": 1}
		# EnableCheckAlready / DisableCheckAlready (FUN_0064ab60 / FUN_0064ab90) set the engine variable named
		# 既読チェック無効 ("read check disabled") to 0 / 1: lines shown meanwhile are not marked as read.
		0x88:
			return {"c": "read_check", "on": true}
		0x89:
			return {"c": "read_check", "on": false}
	return null


static func label(target: int) -> String:
	return "0x%X" % target


static func _ints(args: Array, positions: Array) -> bool:
	return positions.all(func(index: int) -> bool: return index < args.size() and args[index] is int)


static func _kept(value: Variant) -> Variant:
	return null if value is int and value == 99999 else value


## A pan coordinate is a constant, or the current camera position plus an offset.
static func _camera(value: Variant, axis: String) -> bool:
	return value is int or (value is Dictionary and (value.get("camera") == axis or value.get("axis") == axis))
