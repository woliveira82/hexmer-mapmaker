extends GutTest
## Generate map dialog through the main scene: Map menu, settings, preview, Keep edits vs
## Replace, apply as one undo step, settings restored from the map, and Milestone 4
## acceptance (same seed + settings ⇒ same map; the result stays editable).

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const SAVE_PATH: String = "user://test_generate_dialog.hexmer"

var _main: Node2D
var _dialog: GenerateDialog


func before_each() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 40)
	_main.set("map_height", 30)
	add_child_autofree(_main)
	_dialog = _main.get_node("GenerateDialog")


func after_each() -> void:
	for path: String in [SAVE_PATH, SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _controller() -> EditorController:
	return _main.get("_controller") as EditorController


func _map() -> MapData:
	return _controller().map


func _settings(map_seed: int) -> GenerationSettings:
	var settings := GenerationSettings.new()
	settings.map_seed = map_seed
	settings.land_ratio = 0.55
	settings.continent_count = 2
	return settings


func _expected(settings: GenerationSettings) -> GenerationResult:
	return MapGenerator.generate(_map().grid, settings, BiomeRegistry.create_starter(), _main.get("_registry"))


func _layer_codes(index: int) -> PackedInt32Array:
	return _map().get_layers()[index].get_codes()


func _open() -> void:
	(_main.get_node("UI/TopBar") as TopBar).press_map_item(TopBar.MapItem.GENERATE)


## Previews and waits until it is shown. Returns false if it was refused or never came.
func _preview() -> bool:
	if not _dialog.update_preview():
		return false
	await wait_until(func() -> bool: return not _dialog.is_generating(), 20.0)
	return _dialog.get_command() != null


## Opens the dialog for a map that takes long enough to generate to be interrupted.
func _open_large() -> void:
	_main.call("rebuild_map", 400, 300, HexLayout.HexOrientation.POINTY_TOP, 32.0)
	_open()
	_dialog.set_settings(_settings(3))


func _press_preview() -> void:
	(_dialog.get("_preview_button") as Button).pressed.emit()


func test_map_menu_opens_the_dialog() -> void:
	assert_false(_dialog.visible)
	_open()
	assert_true(_dialog.visible)
	assert_not_null(_dialog.get_settings(), "starts with a valid (random) seed")
	assert_eq(_dialog.get_apply_mode(), GenerateCommand.Mode.KEEP_EDITS, "non-destructive by default")
	assert_true(_dialog.get_ok_button().disabled, "Apply waits for a preview")


func test_settings_round_trip_through_the_controls() -> void:
	_open()
	var settings := _settings(123456789012345)
	settings.temperature_bias = -0.3
	settings.variation = 0.8
	_dialog.set_settings(settings)
	assert_eq(_dialog.get_settings().to_dict(), settings.to_dict())


func test_invalid_seed_blocks_preview_and_apply() -> void:
	_open()
	_dialog.get("_seed_edit").text = "12abc"
	_dialog.get("_seed_edit").text_changed.emit("12abc")
	assert_null(_dialog.get_settings())
	assert_false(_dialog.update_preview())
	assert_true(_dialog.get_ok_button().disabled)
	assert_string_contains(_dialog.get_summary(), "whole number")


func test_random_seed_changes_the_seed() -> void:
	_open()
	var before: int = _dialog.get_settings().map_seed
	_dialog.randomize_seed()
	assert_ne(_dialog.get_settings().map_seed, before)
	assert_gt(_dialog.get_settings().map_seed, -1)


func test_preview_shows_the_result_without_changing_the_map() -> void:
	_open()
	var before: PackedInt32Array = _layer_codes(0)
	_dialog.set_settings(_settings(5))
	assert_true(await _preview())
	assert_eq(_layer_codes(0), before, "previewing leaves the map alone")
	assert_false(_dialog.get_ok_button().disabled)
	var image: Image = _dialog.get_preview_image()
	assert_not_null(image)
	assert_true(image.get_width() <= GenerateDialog.PREVIEW_SIZE.x and image.get_height() <= GenerateDialog.PREVIEW_SIZE.y)
	assert_string_contains(_dialog.get_summary(), "hexes change")
	_dialog.set_settings(_settings(6))
	assert_true(_dialog.get_ok_button().disabled, "changing settings makes the preview stale")
	assert_null(_dialog.get_command())


func test_apply_replace_is_one_undo_step() -> void:
	var before: PackedInt32Array = _layer_codes(0)
	_open()
	var settings := _settings(77)
	_dialog.set_settings(settings)
	_dialog.set_apply_mode(GenerateCommand.Mode.REPLACE)
	assert_true(await _preview())
	assert_true(_dialog.apply())
	assert_false(_dialog.visible)
	var expected := _expected(settings)
	assert_eq(_layer_codes(0), expected.base)
	assert_eq(_layer_codes(1), expected.details)
	assert_eq(_layer_codes(2), expected.objects)
	assert_eq(_map().generation, settings.to_dict())
	assert_true((_main.get_node("ProjectFiles") as ProjectFiles).document.is_dirty)
	assert_eq(_controller().undo_stack.undo_description(), "Generate map")
	assert_true(_controller().undo())
	assert_eq(_layer_codes(0), before)
	assert_true(_map().generation.is_empty())


func test_keep_edits_keeps_painted_hexes_and_reopen_restores_settings() -> void:
	_open()
	var first := _settings(1)
	_dialog.set_settings(first)
	_dialog.set_apply_mode(GenerateCommand.Mode.REPLACE)
	await _preview()
	_dialog.apply()
	# Paint on top of the generated map: it stays editable.
	var controller := _controller()
	var hex: Vector2i = HexCoordinates.even_r_to_axial(Vector2i(10, 10))
	var painted: StringName = &"snow" if _map().get_cell(controller.active_layer_id, hex).terrain_id != &"snow" else &"desert"
	controller.active_terrain = painted
	controller.active_tool = EditorController.Tool.PAINT
	controller.primary_pressed(_map().layout.hex_to_pixel(hex))
	controller.primary_released()
	assert_eq(_map().get_cell(_map().get_layers()[0].id, hex).terrain_id, painted)

	_open()
	assert_eq(_dialog.get_settings().to_dict(), first.to_dict(), "reopening shows the map's settings")
	var second := _settings(2)
	_dialog.set_settings(second)
	_dialog.set_apply_mode(GenerateCommand.Mode.KEEP_EDITS)
	assert_true(await _preview())
	assert_string_contains(_dialog.get_summary(), "1 manual edits kept")
	_dialog.apply()
	assert_eq(_map().get_cell(_map().get_layers()[0].id, hex).terrain_id, painted, "manual edit kept")
	var expected := _expected(second)
	var index: int = _map().grid.index_of(hex)
	var base: PackedInt32Array = _layer_codes(0)
	base[index] = expected.base[index]
	assert_eq(base, expected.base, "everything else regenerated")


func test_preview_matches_what_apply_writes() -> void:
	var base_id: int = _map().get_layers()[0].id
	_map().set_cell(base_id, HexCoordinates.even_r_to_axial(Vector2i(3, 3)), MapCell.new(&"snow"))
	_open()
	_dialog.set_settings(_settings(8))
	await _preview()
	var command: GenerateCommand = _dialog.get_command()
	var previewed: PackedInt32Array = command.codes_after(base_id)
	_dialog.apply()
	assert_eq(_layer_codes(0), previewed)


func test_locked_layer_is_reported_and_left_alone() -> void:
	var objects: MapLayer = _map().get_layers()[2]
	_controller().set_layer_locked(objects.id, true)
	_open()
	_dialog.set_settings(_settings(4))
	await _preview()
	assert_string_contains(_dialog.get_summary(), "Natural objects")
	_dialog.apply()
	assert_eq(objects.cell_count(), 0, "locked layer untouched")


func test_milestone4_same_seed_and_settings_reproduce_the_map_after_reopen() -> void:
	_open()
	var settings := _settings(424242)
	_dialog.set_settings(settings)
	_dialog.set_apply_mode(GenerateCommand.Mode.REPLACE)
	await _preview()
	_dialog.apply()
	var generated: Array[PackedInt32Array] = [_layer_codes(0), _layer_codes(1), _layer_codes(2)]
	var files: ProjectFiles = _main.get_node("ProjectFiles")
	assert_true(files.save_to(SAVE_PATH))

	_main.call("new_map")
	assert_ne(_layer_codes(0), generated[0])
	assert_true(files.open_path(SAVE_PATH))
	_open()
	assert_eq(_dialog.get_settings().to_dict(), settings.to_dict(), "settings come back from the file")
	_main.call("new_map")
	_open()
	_dialog.set_settings(settings)
	_dialog.set_apply_mode(GenerateCommand.Mode.REPLACE)
	await _preview()
	_dialog.apply()
	assert_eq([_layer_codes(0), _layer_codes(1), _layer_codes(2)], generated, "same seed + settings ⇒ same map")


# --- Background generation -------------------------------------------------------------------

func test_large_preview_runs_in_the_background() -> void:
	_open_large()
	_press_preview()
	assert_true(_dialog.is_generating(), "returns before it is done")
	assert_true(_dialog.get_ok_button().disabled)
	assert_eq(_dialog.get("_preview_button").text, "Stop")
	assert_true(_dialog.get("_progress_bar").visible)
	var frames: Array[int] = [0]
	await wait_until(func() -> bool:
		frames[0] += 1
		return not _dialog.is_generating(), 20.0)
	assert_gt(frames[0], 3, "frames keep running meanwhile")
	assert_false(_dialog.get_ok_button().disabled)
	assert_eq(_dialog.get("_preview_button").text, "Preview")
	assert_false(_dialog.get("_progress_bar").visible)
	assert_eq(_dialog.get_command().codes_after(_map().get_layers()[1].id), _expected(_settings(3)).details)


func test_stop_cancels_the_preview() -> void:
	_open_large()
	_press_preview()
	_press_preview()
	assert_eq(_dialog.get("_preview_button").text, "Preview")
	await wait_until(func() -> bool: return not _dialog.is_generating(), 20.0)
	assert_null(_dialog.get_command())
	assert_null(_dialog.get_preview_image())
	assert_string_contains(_dialog.get_summary(), "stopped")
	assert_true(await _preview(), "can preview again")


func test_changing_settings_while_generating_drops_the_old_preview() -> void:
	_open_large()
	_dialog.update_preview()
	_dialog.set_settings(_settings(4))
	assert_true(await _preview())
	assert_eq(_dialog.get_command().codes_after(_map().get_layers()[1].id), _expected(_settings(4)).details)


func test_changing_the_mode_while_generating_uses_the_new_mode() -> void:
	_open_large()
	_dialog.update_preview()
	_dialog.set_apply_mode(GenerateCommand.Mode.REPLACE)
	await wait_until(func() -> bool: return not _dialog.is_generating(), 20.0)
	assert_not_null(_dialog.get_command())
	assert_does_not_have(_dialog.get_summary().split(" "), "manual", "Replace keeps nothing")


func test_closing_the_dialog_cancels_and_reopening_works() -> void:
	_open_large()
	_dialog.update_preview()
	_dialog.hide()
	_main.call("rebuild_map", 30, 20, HexLayout.HexOrientation.POINTY_TOP, 32.0)
	_open()
	_dialog.set_settings(_settings(3))
	assert_true(await _preview())
	assert_eq(_dialog.get_command().codes_after(_map().get_layers()[0].id).size(), 600, "for the new map")


func test_closing_the_app_while_generating_stops_it() -> void:
	_open_large()
	_dialog.update_preview()
	remove_child(_main)
	assert_false(_dialog.is_generating(), "thread joined")
