extends SceneTree

const Locale := preload("res://mods/mod_locale.gd")
var failures := 0

func _initialize() -> void:
	var registry := Locale.new()
	var ui := {"menu.title": "Harbor", "optional.caption": ""}
	var story := {"example_intro:0001": "Harbor master."}
	ask(registry.register("example.harbor", "qaa-XA", "Synthetic", ui, story), "registration")
	ask(registry.register("example.ui", "qab", "UI only", ui, {}), "UI-only registration")
	ask(registry.register("example.story", "qac", "Story only", {}, story), "story-only registration")
	ask(registry.locales("ui").size() == 2 and registry.locales("story").size() == 2, "independent catalogs")
	ask(registry.supports("ui", "qaa_xa") and not registry.supports("story", "qab"), "canonical tags and domain availability")
	ask(registry.resolve_ui("qaa-XA", "menu.title", "Vanilla") == "Harbor", "UI lookup")
	ask(registry.resolve_story("qaa-XA", "example_intro", "0001", "Vanilla") == "Harbor master.", "story cue lookup")
	ask(registry.resolve_story("qaa-XA", "other_intro", "0001", "Vanilla") == "Vanilla", "script-scoped fallback")
	ask(registry.resolve_ui("qaa-XA", "missing", "Vanilla") == "Vanilla", "missing-key fallback")
	ask(registry.resolve_ui("qaa", "menu.title", "Vanilla") == "Vanilla", "exact locale, no implicit sibling or parent switching")
	ask(registry.resolve_ui("qaa-XA", "optional.caption", "Vanilla").is_empty(), "explicit empty translation")
	ui["menu.title"] = "Mutated externally"
	ask(registry.resolve_ui("qaa-XA", "menu.title", "Vanilla") == "Harbor", "protect registered snapshot")
	ask(not registry.register("example.other", "QAA_xa", "Conflict", ui, story), "collision is rejected")
	ask(not registry.register("example.other", "en_US", "Reserved", ui, story), "built-in English variants protected")
	ask(not registry.register("example.other", "ja", "Reserved", ui, story), "built-in Japanese variants protected")
	ask(not registry.register("example.other", "qad", "Bad", ui, {"badcue": "Wrong"}), "malformed story key")
	ask(not registry.supports("ui", "qad"), "failed registration is atomic")
	ask(not registry.register("example.other", "123", "Bad", ui, {}), "tag needs language letters")
	ask(not registry.register("example.other", "qad", "Bad", {"menu.title": 42}, {}), "messages require string values")
	ask(Locale.new().locales("ui").is_empty(), "separate runtime starts empty")
	print("Mod locale: %d failures" % failures)
	quit(int(failures != 0))

func ask(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)
