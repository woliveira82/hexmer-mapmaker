extends GutTest
## File workflow through the main scene: Save / Open, the unsaved-changes prompt, errors,
## warnings, and Milestone 3 acceptance (saving and reopening preserves terrain, sprites,
## layers and settings).

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const PATH_A: String = "user://test_project_files_a.hexmer"
const PATH_B: String = "user://test_project_files_b.hexmer"
const PATH_BAD: String = "user://test_project_files_bad.hexmer"

var _main: Node2D
var _controller: EditorController
var _files: ProjectFiles


func before_each() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 20)
	_main.set("map_height", 12)
	add_child_autofree(_main)
	_controller = _main.get("_controller")
	_files = _main.get_node("ProjectFiles")


func after_each() -> void:
	for path: String in [PATH_A, PATH_B, PATH_BAD]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _map() -> MapData:
	return _controller.map


func _paint(hex: Vector2i, terrain: StringName) -> void:
	_controller.active_terrain = terrain
	_controller.active_tool = EditorController.Tool.PAINT
	_controller.primary_pressed(_controller.layout.hex_to_pixel(hex))
	_controller.primary_released()


## Returns the set of sprite textures the terrain chunks draw.
func _textures_drawn() -> Dictionary:
	var renderer: TerrainRenderer = _main.get_node("TerrainRenderer")
	var textures: Dictionary = {}
	for chunk: TerrainChunk in renderer.get_chunks():
		for batch: TerrainChunk.Batch in chunk.build_batches():
			if batch.texture != null:
				textures[batch.texture] = true
	return textures


func _top_bar() -> TopBar:
	return _main.get_node("UI/TopBar")


# --- Acceptance -----------------------------------------------------------------------------

func test_save_and_reopen_preserves_terrain_sprites_layers_and_settings() -> void:
	var panel: MapSettingsPanel = _main.get_node("UI/RightColumn/MapSettingsPanel")
	panel.set_settings(18, 9, HexLayout.HexOrientation.FLAT_TOP, 40.0)
	panel.apply()
	_paint(Vector2i(2, 2), &"water")
	_paint(Vector2i(5, 3), &"mountains")
	var details: int = _map().get_layers()[1].id
	_controller.active_layer_id = details
	_paint(Vector2i(4, 4), &"forest")
	var added: MapLayer = _controller.add_layer("Roads")
	_paint(Vector2i(6, 1), &"desert")
	_controller.rename_layer(details, "Details")
	_controller.set_layer_visible(added.id, false)
	_controller.set_layer_locked(details, true)
	_controller.move_layer(added.id, 0)
	var camera: MapCamera = _main.get_node("MapCamera")
	camera.zoom_by(2.0)
	camera.pan_by_screen(Vector2(30, -20))
	var saved_camera: Vector2 = camera.position
	var saved_zoom: float = camera.get_zoom_level()
	var expected: String = MapSerializer.to_json(_map())
	var textures: Dictionary = _textures_drawn()

	assert_true(_files.save_to(PATH_A))
	assert_false(_files.document.is_dirty)
	_main.call("new_map")
	assert_ne(MapSerializer.to_json(_map()), expected, "new map replaced the content")
	assert_true(_files.open_path(PATH_A))

	assert_eq(MapSerializer.to_json(_map()), expected, "cells, variants, layers and settings identical")
	assert_eq(_controller.grid.width, 18)
	assert_eq(_controller.layout.orientation, HexLayout.HexOrientation.FLAT_TOP)
	assert_eq(_controller.layout.hex_size, Vector2(40, 40))
	assert_eq(_main.get("map_width"), 18, "Main settings follow the opened map")
	assert_almost_eq(camera.position, saved_camera, Vector2(0.01, 0.01), "camera position restored")
	assert_almost_eq(camera.get_zoom_level(), saved_zoom, 0.0001, "zoom restored")
	assert_eq(_files.document.path, PATH_A)
	assert_false(_files.document.is_dirty, "freshly opened map is clean")
	assert_eq(_top_bar().get_title(), PATH_A.get_file())
	assert_false(_files.get_message_dialog().visible, "no warnings for a normal map")
	assert_gt(textures.size(), 3, "several sprite textures drawn before saving")
	assert_eq(_textures_drawn(), textures, "the same sprites are drawn after reopening")
	# The opened map is live: edits and undo work on it. (The bottom layer, active after
	# opening, is the hidden "Roads"; paint on the base layer above it.)
	_controller.active_layer_id = _map().get_layers()[1].id
	_paint(Vector2i(1, 1), &"snow")
	assert_true(_files.document.is_dirty)
	assert_true(_controller.undo())


# --- Save / dirty state ---------------------------------------------------------------------

func test_title_tracks_unsaved_changes() -> void:
	assert_eq(_top_bar().get_title(), "Untitled")
	_paint(Vector2i(1, 1), &"water")
	assert_eq(_top_bar().get_title(), "Untitled*")
	assert_true(_files.save_to(PATH_A.get_basename()), "extension added when missing")
	assert_eq(_files.document.path, PATH_A)
	assert_true(FileAccess.file_exists(PATH_A))
	assert_eq(_top_bar().get_title(), PATH_A.get_file())


func test_save_writes_to_the_current_file() -> void:
	assert_true(_files.save_to(PATH_A))
	_paint(Vector2i(3, 3), &"desert")
	_files.save()
	assert_false(_files.document.is_dirty)
	var loaded: MapData = MapSerializer.load_file(PATH_A).map
	assert_eq(MapSerializer.to_json(loaded), MapSerializer.to_json(_map()))


func test_save_of_an_untitled_map_asks_for_a_file() -> void:
	_files.save()
	assert_true(_files.get_save_dialog().visible)
	_files.get_save_dialog().hide()


func test_save_failure_shows_an_error_and_stays_dirty() -> void:
	_paint(Vector2i(1, 1), &"water")
	assert_false(_files.save_to("user://no_such_dir/deeper/map.hexmer"))
	assert_true(_files.get_message_dialog().visible)
	assert_string_contains(_files.get_message_dialog().title, "Could not save")
	assert_true(_files.document.is_dirty)


# --- Open errors and warnings ---------------------------------------------------------------

func test_opening_a_bad_file_shows_an_error_and_keeps_the_map() -> void:
	_paint(Vector2i(1, 1), &"water")
	var before: MapData = _map()
	var file := FileAccess.open(PATH_BAD, FileAccess.WRITE)
	file.store_string("{\"format_version\": 1, \"map\": {\"width\": -3}}")
	file.close()
	assert_false(_files.open_path(PATH_BAD))
	assert_eq(_map(), before, "current map untouched")
	assert_true(_files.document.is_dirty, "unsaved changes still flagged")
	var dialog: AcceptDialog = _files.get_message_dialog()
	assert_true(dialog.visible)
	assert_string_contains(dialog.dialog_text, "width")


func test_opening_a_missing_file_shows_an_error() -> void:
	assert_false(_files.open_path("user://nope.hexmer"))
	assert_string_contains(_files.get_message_dialog().dialog_text, "not found")


func test_unknown_terrains_and_folders_are_reported_and_kept() -> void:
	var map := MapData.new(HexGrid.new(3, 3), HexLayout.new())
	var layer := map.add_layer("Base")
	map.set_cell(layer.id, Vector2i(1, 1), MapCell.new(&"lost_terrain", 4))
	map.set_cell(layer.id, Vector2i(0, 0), MapCell.new(&"water"))
	map.terrain_sources = [TerrainRegistry.STARTER_TERRAIN_DIR, "res://no/such/folder"]
	assert_eq(MapSerializer.save_file(PATH_B, map), "")
	assert_true(_files.open_path(PATH_B))
	var dialog: AcceptDialog = _files.get_message_dialog()
	assert_true(dialog.visible)
	assert_string_contains(dialog.dialog_text, "lost_terrain")
	assert_string_contains(dialog.dialog_text, "res://no/such/folder")
	assert_false(dialog.dialog_text.contains("water"), "known terrains are not reported")
	assert_eq(_map().get_cell(_map().get_layers()[0].id, Vector2i(1, 1)).terrain_id, &"lost_terrain")
	assert_true(_files.save_to(PATH_B))
	assert_eq(MapSerializer.to_json(MapSerializer.load_file(PATH_B).map), MapSerializer.to_json(map),
		"saved back unchanged")


# --- Unsaved-changes prompt -----------------------------------------------------------------

func test_clean_map_is_replaced_without_asking() -> void:
	var before: MapData = _map()
	_top_bar().press_item(TopBar.FileItem.NEW)
	assert_false(_files.get_unsaved_dialog().visible)
	assert_ne(_map(), before)


func test_cancel_keeps_the_unsaved_map() -> void:
	_paint(Vector2i(1, 1), &"water")
	var before: MapData = _map()
	_top_bar().press_item(TopBar.FileItem.NEW)
	assert_true(_files.get_unsaved_dialog().visible)
	assert_string_contains(_files.get_unsaved_dialog().dialog_text, "Untitled")
	assert_eq(_map(), before, "nothing happens until answered")
	_files.answer_unsaved_prompt("cancel")
	assert_eq(_map(), before)
	assert_true(_files.document.is_dirty)


func test_dont_save_discards_and_continues() -> void:
	_paint(Vector2i(1, 1), &"water")
	var before: MapData = _map()
	_top_bar().press_item(TopBar.FileItem.NEW)
	_files.answer_unsaved_prompt("discard")
	assert_false(_files.get_unsaved_dialog().visible)
	assert_ne(_map(), before)
	assert_false(_files.document.is_dirty)


func test_save_then_continue_with_a_saved_file() -> void:
	assert_true(_files.save_to(PATH_A))
	_paint(Vector2i(2, 2), &"forest")
	var expected: String = MapSerializer.to_json(_map())
	_top_bar().press_item(TopBar.FileItem.NEW)
	_files.answer_unsaved_prompt("save")
	assert_eq(MapSerializer.to_json(MapSerializer.load_file(PATH_A).map), expected, "changes saved")
	assert_false(_files.document.has_path(), "then the new untitled map replaced it")


func test_save_then_continue_with_an_untitled_map_asks_for_a_file() -> void:
	_paint(Vector2i(2, 2), &"forest")
	var before: MapData = _map()
	_top_bar().press_item(TopBar.FileItem.NEW)
	_files.answer_unsaved_prompt("save")
	var dialog: FileDialog = _files.get_save_dialog()
	assert_true(dialog.visible)
	assert_eq(_map(), before, "waits for the file name")
	dialog.file_selected.emit(PATH_A)
	dialog.hide()
	assert_true(FileAccess.file_exists(PATH_A))
	assert_ne(_map(), before, "new map after saving")


func test_map_settings_apply_asks_before_discarding() -> void:
	_paint(Vector2i(1, 1), &"water")
	var before: MapData = _map()
	var panel: MapSettingsPanel = _main.get_node("UI/RightColumn/MapSettingsPanel")
	panel.apply()
	assert_true(_files.get_unsaved_dialog().visible)
	assert_eq(_map(), before)
	_files.answer_unsaved_prompt("cancel")


# --- Menu -----------------------------------------------------------------------------------

func test_file_menu_items_use_input_map_shortcuts() -> void:
	var popup: PopupMenu = _top_bar().get_file_popup()
	for item: TopBar.FileItem in TopBar.ITEM_ACTIONS:
		var action: StringName = TopBar.ITEM_ACTIONS[item]
		assert_true(InputMap.has_action(action), "%s in the InputMap" % action)
		var shortcut: Shortcut = popup.get_item_shortcut(popup.get_item_index(item))
		assert_not_null(shortcut, "%s has a shortcut" % action)
		assert_eq(shortcut.events, InputMap.action_get_events(action))
	var save: Shortcut = popup.get_item_shortcut(popup.get_item_index(TopBar.FileItem.SAVE))
	var ctrl_s := InputEventKey.new()
	ctrl_s.keycode = KEY_S
	ctrl_s.ctrl_pressed = true
	ctrl_s.pressed = true
	assert_true(save.matches_event(ctrl_s))
	ctrl_s.shift_pressed = true
	assert_false(save.matches_event(ctrl_s), "Ctrl+Shift+S is Save As, not Save")


func test_untitled_maps_are_saved_in_the_maps_folder() -> void:
	var maps: String = ProjectFiles.maps_dir()
	assert_eq(maps, ProjectSettings.globalize_path("res://maps").simplify_path())
	assert_true(DirAccess.dir_exists_absolute(maps))
	_files.save_as()
	var dialog: FileDialog = _files.get_save_dialog()
	assert_eq(dialog.current_dir.simplify_path(), maps)
	dialog.hide()


func test_saved_maps_are_saved_next_to_their_file() -> void:
	_files.document.mark_saved(OS.get_user_data_dir().path_join("some_map.hexmer"))
	_files.save_as()
	var dialog: FileDialog = _files.get_save_dialog()
	assert_eq(dialog.current_dir.simplify_path(), OS.get_user_data_dir().simplify_path())
	dialog.hide()
