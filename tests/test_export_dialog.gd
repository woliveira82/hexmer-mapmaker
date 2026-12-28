extends GutTest
## Export PNG from the main scene: menu item, options, size limit, export and messages.

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const PNG_PATH: String = "user://test_export_dialog.png"

var _main: Node2D
var _dialog: ExportDialog
var _files: ProjectFiles


func before_each() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 20)
	_main.set("map_height", 12)
	add_child_autofree(_main)
	_dialog = _main.get_node("ExportDialog")
	_files = _main.get_node("ProjectFiles")


func after_each() -> void:
	for path: String in [PNG_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _map() -> MapData:
	return (_main.get("_controller") as EditorController).map


func test_menu_item_opens_the_dialog_at_full_size() -> void:
	assert_false(_dialog.visible)
	(_main.get_node("UI/TopBar") as TopBar).press_item(TopBar.FileItem.EXPORT_PNG)
	assert_true(_dialog.visible)
	var settings: MapImageRenderer.Settings = _dialog.get_settings()
	assert_eq(settings.scale, 1.0, "small maps start at 100 %")
	assert_false(settings.show_grid)
	assert_eq(_dialog.get_output_size(), MapImageRenderer.output_size(_map(), settings))
	assert_false(_dialog.get_ok_button().disabled)


func test_options_change_the_settings() -> void:
	_main.call("show_export_dialog")
	_dialog.set_options(50.0, true, true)
	var settings: MapImageRenderer.Settings = _dialog.get_settings()
	assert_eq(settings.scale, 0.5)
	assert_true(settings.show_grid)
	assert_eq(settings.background.a, 0.0, "transparent")
	_dialog.set_options(50.0, false, false)
	assert_eq(_dialog.get_settings().background.a, 1.0, "opaque background colour")


func test_large_maps_start_at_the_largest_allowed_scale() -> void:
	_main.call("rebuild_map", 1000, 1000, HexLayout.HexOrientation.POINTY_TOP, 32.0)
	_main.call("show_export_dialog")
	assert_lt(_dialog.get_settings().scale, 1.0)
	assert_true(MapImageRenderer.is_size_allowed(_dialog.get_output_size()))
	_dialog.set_options(100.0, false, false)
	assert_true(_dialog.get_ok_button().disabled, "too-large sizes can't be exported")


func test_export_writes_the_png_and_reports_it() -> void:
	_main.call("show_export_dialog")
	_dialog.set_options(25.0, true, false)
	assert_eq(_dialog.export_to(PNG_PATH.get_basename()), "", "extension added")
	var image := Image.load_from_file(PNG_PATH)
	assert_eq(image.get_size(), _dialog.get_output_size())
	var message: AcceptDialog = _files.get_message_dialog()
	assert_true(message.visible)
	assert_string_contains(message.dialog_text, "Exported")


func test_export_failure_is_reported() -> void:
	_main.call("show_export_dialog")
	assert_ne(_dialog.export_to("user://no_such_dir/x/out.png"), "")
	assert_eq(_files.get_message_dialog().title, "Could not export PNG")


func test_export_does_not_change_the_map_or_its_saved_state() -> void:
	var before: String = MapSerializer.to_json(_map())
	_main.call("show_export_dialog")
	_dialog.export_to(PNG_PATH)
	assert_eq(MapSerializer.to_json(_map()), before)
	assert_false(_files.document.is_dirty)


func test_first_export_starts_in_the_maps_folder() -> void:
	_main.call("show_export_dialog")
	assert_eq(_dialog.get_file_dialog().current_dir.simplify_path(), ProjectFiles.maps_dir())
	_dialog.get_file_dialog().current_dir = OS.get_user_data_dir()
	_dialog.hide()
	_main.call("show_export_dialog")
	assert_eq(_dialog.get_file_dialog().current_dir.simplify_path(), OS.get_user_data_dir().simplify_path(),
		"later exports start where the last one went")
	_dialog.hide()


func test_labels_option_controls_annotations() -> void:
	_main.call("show_export_dialog")
	assert_true(_dialog.get_settings().show_annotations, "on by default")
	_dialog.set_options(100.0, false, false, false)
	assert_false(_dialog.get_settings().show_annotations)
	_dialog.hide()
