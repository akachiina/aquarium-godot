extends RefCounted
## How much is kept in memory and how far ahead the story reads, by device. `-- --cache-mb=N` on the
## command line replaces the picture budget.

const MB := 1048576
const IMAGE_MB := 256
const MOBILE_IMAGE_MB := 256
const VOICES := 64 # decoded voice files kept; more than the farthest read-ahead
const EFFECTS := 32
const SCENES := 6 # parsed scripts kept
const GLYPHS := 2000 # narration letters kept drawn, about 6.6 KB each


## The sizes "Image Cache Size" can take, in MB: the original's 8 to 128 times eight, and 0 for none.
const CACHE_STEPS := [0, 64, 128, 256, 512, 1024]


## The picture budget: the command line's `--cache-mb=N` first, then `setting` (the value of
## settings.cfg's `image_cache_mb`, the default if it is not one of CACHE_STEPS), then the device's.
static func image_bytes(args := OS.get_cmdline_user_args(), mobile := OS.has_feature("mobile"),
		setting: Variant = null) -> int:
	for argument: String in args:
		var value := argument.trim_prefix("--cache-mb=")
		if value != argument and value.is_valid_int() and value.to_int() >= 0:
			return value.to_int() * MB
	if setting != null:
		return (setting if setting is int and CACHE_STEPS.has(setting) else IMAGE_MB) * MB
	return (MOBILE_IMAGE_MB if mobile else IMAGE_MB) * MB


## Lines whose pictures are kept while the story reads ahead: with no cache, only the next.
static func pinned_lines(budget_bytes: int) -> int:
	return 1 if budget_bytes == 0 else 3


## Lines read ahead; `rush` when they are going by fast.
static func depth(rush: bool, mobile := OS.has_feature("mobile"), budget_bytes := -1) -> int:
	if budget_bytes == 0:
		return 1
	if mobile:
		return 12 if rush else 4
	return 24 if rush else 8
