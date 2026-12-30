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
	# The dialog adds its file and progress windows deferred.
	await get_tree().process_frame


func after_each() -> void:
	for path: String in [PNG_PATH, PNG_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _map() -> MapData:
	return (_main.get("_controller") as EditorController).map


## Exports in the background and waits for it to end.
func _export(path: String) -> void:
	_dialog.export_to(path)
	await wait_until(func() -> bool: return not _dialog.is_exporting(), 20.0)


## A map whose export takes long enough to be interrupted.
func _open_slow_export() -> void:
	_main.call("rebuild_map", 300, 300, HexLayout.HexOrientation.POINTY_TOP, 32.0)
	_map().fill_layer(_map().get_layers()[0].id, MapCell.new(&"grassland"))
	_main.call("show_export_dialog")
	_dialog.set_options(20.0, true, false)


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
	assert_true(MapImageRenderer.is_image_size(_dialog.get_output_size()), "a size most programs can open")
	assert_does_not_have(_dialog.get("_size_label").text.split("\n"), ExportDialog.LARGE_IMAGE_NOTE)
	_dialog.set_options(100.0, false, false)
	assert_false(_dialog.get_ok_button().disabled, "larger files are allowed, with a note")
	assert_has(_dialog.get("_size_label").text.split("\n"), ExportDialog.LARGE_IMAGE_NOTE)
	_dialog.set_options(200.0, false, false)
	assert_true(_dialog.get_ok_button().disabled, "too-large sizes can't be exported")

func test_export_writes_the_png_and_reports_it() -> void:
	_main.call("show_export_dialog")
	_dialog.set_options(25.0, true, false)
	watch_signals(_dialog)
	await _export(PNG_PATH.get_basename())
	assert_signal_emitted_with_parameters(_dialog, "export_finished", [PNG_PATH, _dialog.get_output_size(), ""])
	assert_false(_dialog.get_progress_dialog().visible)
	var image := Image.load_from_file(PNG_PATH)
	assert_eq(image.get_size(), _dialog.get_output_size())
	var message: AcceptDialog = _files.get_message_dialog()
	assert_true(message.visible)
	assert_string_contains(message.dialog_text, "Exported")


func test_export_failure_is_reported() -> void:
	_main.call("show_export_dialog")
	await _export("user://no_such_dir/x/out.png")
	assert_eq(_files.get_message_dialog().title, "Could not export PNG")


func test_export_does_not_change_the_map_or_its_saved_state() -> void:
	var before: String = MapSerializer.to_json(_map())
	_main.call("show_export_dialog")
	await _export(PNG_PATH)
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


func test_export_runs_in_the_background_with_progress() -> void:
	_open_slow_export()
	_dialog.export_to(PNG_PATH)
	assert_true(_dialog.is_exporting(), "returns before the export is done")
	assert_true(_dialog.get_progress_dialog().visible)
	var frames: Array[int] = [0]
	await wait_until(func() -> bool:
		frames[0] += 1
		return not _dialog.is_exporting(), 20.0)
	assert_gt(frames[0], 3, "frames keep running meanwhile")
	assert_true(FileAccess.file_exists(PNG_PATH))


func test_cancel_keeps_an_existing_file_and_reports_nothing() -> void:
	var old := FileAccess.open(PNG_PATH, FileAccess.WRITE)
	old.store_string("old")
	old.close()
	_open_slow_export()
	watch_signals(_dialog)
	_dialog.export_to(PNG_PATH)
	_dialog.get_progress_dialog().get_ok_button().pressed.emit()
	await wait_until(func() -> bool: return not _dialog.is_exporting(), 20.0)
	assert_signal_emitted(_dialog, "export_cancelled")
	assert_signal_not_emitted(_dialog, "export_finished")
	assert_false(_dialog.get_progress_dialog().visible)
	assert_eq(FileAccess.get_file_as_string(PNG_PATH), "old")
	assert_false(FileAccess.file_exists(PNG_PATH + ".tmp"))


func test_closing_the_app_during_an_export_stops_it() -> void:
	_open_slow_export()
	_dialog.export_to(PNG_PATH)
	remove_child(_main)
	assert_false(_dialog.is_exporting(), "thread joined")
	assert_false(FileAccess.file_exists(PNG_PATH))
