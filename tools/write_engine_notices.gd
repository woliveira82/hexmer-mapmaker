extends SceneTree
## Writes the license notices of the Godot engine and the libraries inside it, which must
## accompany every exported build, to the file given after "--". Used by build_windows.sh.


func _initialize() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Could not write %s: %s" % [path, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	file.store_line("This program is made with the Godot Engine (https://godotengine.org).\n")
	file.store_line(Engine.get_license_text())
	file.store_line("\n=== Components of the Godot Engine ===\n")
	for component: Dictionary in Engine.get_copyright_info():
		file.store_line(component["name"])
		for part: Dictionary in component["parts"]:
			for line: String in part["copyright"]:
				file.store_line("  © " + line)
			file.store_line("  License: %s\n" % part["license"])
	file.store_line("=== License texts ===\n")
	var licenses: Dictionary = Engine.get_license_info()
	for license_name: String in licenses:
		file.store_line("--- %s ---\n\n%s\n" % [license_name, licenses[license_name]])
	file.close()
	quit()
