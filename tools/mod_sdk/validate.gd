extends SceneTree
## Inspect only. Never mount or execute code from the author's package.
const Package := preload("res://mods/mod_package.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("Expected ZIP path and an empty scratch PCK path.")
		quit(2)
		return
	var source := FileAccess.open(args[0], FileAccess.READ)
	var inspected := Package.inspect_zip(source)
	if not inspected.ok:
		printerr("Mod rejected: ", inspected.error)
		quit(1)
		return
	if not Package.copy_member(source, inspected.pack, args[1]):
		printerr("Could not prepare the PCK for inspection.")
		quit(1)
		return
	var checked := Package.inspect_pack(args[1], inspected.manifest)
	if not checked.ok:
		printerr("Mod rejected: ", checked.error)
		quit(1)
		return
	print("AQUARIUM_MOD_PACKAGE_OK")
	quit()
