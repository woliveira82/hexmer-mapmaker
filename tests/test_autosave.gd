extends GutTest
## Autosave and crash recovery: when copies are written and deleted, finding abandoned ones,
## and recovering them through the main scene.

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const FOLDER: String = "user://test_autosave"
const PROJECT: String = "user://test_autosave_project.hexmer"
const MAX_WAIT_FRAMES: int = 600

var _main: Node2D
var _files: ProjectFiles
var _controller: EditorController
var _autosave: Autosave
var _dialog: RecoveryDialog


func before_each() -> void:
	_clean()


func after_each() -> void:
	if is_instance_valid(_main):
		_main.free()
	_clean()


func _clean() -> void:
	if DirAccess.dir_exists_absolute(FOLDER):
		for file: String in DirAccess.get_files_at(FOLDER):
			DirAccess.remove_absolute(FOLDER.path_join(file))
		DirAccess.remove_absolute(FOLDER)
	if FileAccess.file_exists(PROJECT):
		DirAccess.remove_absolute(PROJECT)


func _start() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 20)
	_main.set("map_height", 12)
	(_main.get_node("Autosave") as Autosave).folder = FOLDER
	add_child(_main)
	_files = _main.get_node("ProjectFiles")
	_controller = _main.get("_controller")
	_autosave = _main.get_node("Autosave")
	_dialog = _main.get_node("RecoveryDialog")
	await get_tree().process_frame


func _paint(col: int) -> void:
	_controller.map.set_cell(_controller.map.get_layers()[0].id, Vector2i(col, 0), MapCell.new(&"water"))


func _wait_for_writing() -> void:
	for i: int in MAX_WAIT_FRAMES:
		if not _autosave.is_writing():
			return
		await get_tree().process_frame
	fail_test("autosave did not finish")


func _copy_path() -> String:
	return _autosave.get_store().map_path()


## Leaves a recovery copy as a crashed editor would, and returns its map as JSON.
func _leave_copy(session: String, original: String, terrain: StringName = &"desert") -> String:
	var store := RecoveryStore.new(FOLDER, session)
	assert_eq(store.write_info(original), "")
	var map := MapData.create_default(HexGrid.new(7, 5), HexLayout.new())
	map.set_cell(map.get_layers()[1].id, Vector2i(2, 2), MapCell.new(terrain))
	assert_eq(MapSerializer.save_file(store.map_path(), map), "")
	return MapSerializer.to_json(map)


## Starts the editor treating every other session as gone.
func _start_after_crash() -> void:
	await _start()
	_autosave.get_store().stale_seconds = -1
	_autosave.call("_check_abandoned")


# --- Snapshots ------------------------------------------------------------------------------

func test_snapshot_is_equal_and_independent() -> void:
	var map := MapData.create_default(HexGrid.new(6, 5, HexCoordinates.OffsetType.EVEN_Q), HexLayout.new(HexLayout.HexOrientation.FLAT_TOP))
	var id: int = map.get_layers()[0].id
	map.map_seed = 9
	map.metadata = {"tags": ["a"]}
	map.set_cell(id, Vector2i(1, 1), MapCell.new(&"water", 3))
	map.set_annotation(id, Vector2i(2, 1), MapAnnotation.new("Town"))
	map.set_layer_locked(id, true)
	var before: String = MapSerializer.to_json(map)
	var copy: MapData = map.snapshot()
	assert_eq(MapSerializer.to_json(copy), before)
	map.set_cell(id, Vector2i(1, 1), null)
	map.set_annotation(id, Vector2i(2, 1), null)
	map.rename_layer(id, "Other")
	(map.metadata["tags"] as Array).append("b")
	assert_eq(MapSerializer.to_json(copy), before, "edits don't reach the snapshot")
	assert_eq(copy.add_layer("x").id, map.add_layer("x").id, "same next layer ID")


func test_cancelled_save_leaves_the_target_alone() -> void:
	var map := MapData.create_default(HexGrid.new(3, 3), HexLayout.new())
	assert_eq(MapSerializer.save_file(PROJECT, map), "")
	var before: String = FileAccess.get_file_as_string(PROJECT)
	map.fill_layer(1, MapCell.new(&"water"))
	var progress := JobProgress.new()
	progress.cancel()
	assert_eq(MapSerializer.save_file(PROJECT, map, {}, MapCell.terrain_ids(), progress), "")
	assert_eq(FileAccess.get_file_as_string(PROJECT), before)
	assert_false(FileAccess.file_exists(PROJECT + ".tmp"))


# --- Writing --------------------------------------------------------------------------------

func test_copies_are_written_only_for_unsaved_changes() -> void:
	await _start()
	_autosave.save_if_changed()
	assert_false(_autosave.is_writing(), "a clean map needs no copy")
	_paint(1)
	_autosave.save_if_changed()
	_paint(2)
	await _wait_for_writing()
	var loaded: MapSerializer.LoadResult = MapSerializer.load_file(_copy_path())
	assert_eq(loaded.error, "")
	assert_true(loaded.editor_state.has("camera"))
	var id: int = loaded.map.get_layers()[0].id
	assert_eq(loaded.map.get_cell(id, Vector2i(1, 0)).terrain_id, &"water")
	assert_ne(loaded.map.get_cell(id, Vector2i(2, 0)).terrain_id, &"water", "edited after the copy began")
	assert_true(_files.document.is_dirty, "the map still counts as unsaved")
	_autosave.save_if_changed()
	assert_true(_autosave.is_writing(), "the later edit needs a new copy")
	await _wait_for_writing()
	_autosave.save_if_changed()
	assert_false(_autosave.is_writing(), "nothing changed since")


func test_saving_deletes_the_copy() -> void:
	await _start()
	_paint(1)
	_autosave.save_if_changed()
	await _wait_for_writing()
	assert_true(FileAccess.file_exists(_copy_path()))
	assert_true(_files.save_to(PROJECT))
	assert_eq(DirAccess.get_files_at(FOLDER).size(), 0)


func test_saving_or_replacing_the_map_while_writing_leaves_no_copy() -> void:
	await _start()
	for finish: Callable in [_files.save_to.bind(PROJECT), _main.new_map]:
		_paint(1)
		_autosave.save_if_changed()
		assert_true(_autosave.is_writing())
		finish.call()
		await _wait_for_writing()
		assert_eq(DirAccess.get_files_at(FOLDER).size(), 0)


func test_normal_exit_deletes_the_copy_even_while_writing() -> void:
	for wait: bool in [true, false]:
		await _start()
		_paint(1)
		_autosave.save_if_changed()
		if wait:
			await _wait_for_writing()
		_main.free()
		assert_eq(DirAccess.get_files_at(FOLDER).size(), 0)


func test_failure_is_reported_once_and_the_map_stays_editable() -> void:
	var blocker := FileAccess.open(FOLDER, FileAccess.WRITE)  # a file where the folder should be
	blocker.close()
	await _start()
	watch_signals(_autosave)
	_paint(1)
	_autosave.save_if_changed()
	_paint(2)
	_autosave.save_if_changed()
	assert_signal_emit_count(_autosave, "failed", 1)
	assert_true(_files.get_message_dialog().visible)
	assert_true(_files.document.is_dirty)
	DirAccess.remove_absolute(FOLDER)


# --- Finding abandoned copies ---------------------------------------------------------------

func test_running_sessions_are_not_abandoned() -> void:
	_leave_copy("other", PROJECT)
	var store := RecoveryStore.new(FOLDER, "me")
	assert_eq(store.find_abandoned().size(), 0)
	assert_true(store.has_running_others())
	store.stale_seconds = -1
	assert_false(store.has_running_others())
	var found: Array[RecoveryStore.Entry] = store.find_abandoned()
	assert_eq(found.size(), 1)
	assert_eq(found[0].original_path, PROJECT)
	store.write_info("")
	_leave_copy("me", "")
	assert_eq(store.find_abandoned().size(), 1, "a session's own copy isn't offered to it")


func test_broken_info_still_offers_the_map() -> void:
	_leave_copy("other", PROJECT)
	var file := FileAccess.open(FOLDER.path_join("other.json"), FileAccess.WRITE)
	file.store_string("{oops")
	file.close()
	var store := RecoveryStore.new(FOLDER, "me")
	store.stale_seconds = -1
	assert_eq(store.find_abandoned()[0].original_path, "")


# --- Recovering -----------------------------------------------------------------------------

func test_recover_opens_the_copy_as_unsaved_changes() -> void:
	var expected: String = _leave_copy("crashed", PROJECT)
	await _start_after_crash()
	assert_true(_dialog.visible)
	await wait_process_frames(3)
	var needed: Vector2 = _dialog.get_contents_minimum_size()
	assert_true(needed.x <= RecoveryDialog.DIALOG_SIZE.x and needed.y <= RecoveryDialog.DIALOG_SIZE.y,
		"content %s fits, so the buttons are on screen" % needed)
	assert_string_contains(_dialog.get_list().get_item_text(0), PROJECT.get_file())
	_dialog.confirmed.emit()
	assert_false(_dialog.visible)
	assert_eq(MapSerializer.to_json(_controller.map), expected)
	assert_eq(_files.document.path, PROJECT)
	assert_true(_files.document.is_dirty)
	assert_false(FileAccess.file_exists(PROJECT), "the project file is only written by Save")
	assert_true(FileAccess.file_exists(FOLDER.path_join("crashed.hexmer")), "kept until there is a new copy")
	await _wait_for_writing()
	assert_false(FileAccess.file_exists(FOLDER.path_join("crashed.hexmer")))
	assert_eq(MapSerializer.to_json(MapSerializer.load_file(_copy_path()).map), expected)


func test_recover_asks_before_replacing_unsaved_work() -> void:
	_leave_copy("crashed", "")
	await _start_after_crash()
	_paint(1)
	var before: MapData = _controller.map
	_dialog.confirmed.emit()
	assert_true(_files.get_unsaved_dialog().visible)
	_files.answer_unsaved_prompt("cancel")
	assert_eq(_controller.map, before)
	assert_true(FileAccess.file_exists(FOLDER.path_join("crashed.hexmer")))


func test_copy_older_than_its_project_opens_untitled() -> void:
	_leave_copy("crashed", PROJECT)
	await wait_seconds(1.1)  # file times are in whole seconds
	assert_eq(MapSerializer.save_file(PROJECT, MapData.create_default(HexGrid.new(3, 3), HexLayout.new())), "")
	await _start_after_crash()
	_dialog.confirmed.emit()
	assert_eq(_controller.map.grid.width, 7)
	assert_false(_files.document.has_path(), "Save must not overwrite the newer file")
	assert_true(_files.get_message_dialog().visible)


func test_unreadable_copy_is_kept_and_reported() -> void:
	_leave_copy("crashed", "")
	var path: String = FOLDER.path_join("crashed.hexmer")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{")
	file.close()
	await _start_after_crash()
	var before: MapData = _controller.map
	_dialog.confirmed.emit()
	assert_true(_files.get_message_dialog().visible)
	assert_eq(_controller.map, before)
	assert_true(FileAccess.file_exists(path))


func test_not_now_keeps_and_delete_asks_first() -> void:
	_leave_copy("a", "")
	_leave_copy("b", PROJECT)
	await _start_after_crash()
	assert_eq(_dialog.get_list().item_count, 2)
	_dialog.hide()
	assert_eq(DirAccess.get_files_at(FOLDER).size(), 4, "not now deletes nothing")
	(_main.get_node("UI/TopBar") as TopBar).press_item(TopBar.FileItem.RECOVER)
	assert_true(_dialog.visible, "offered again from the File menu")
	_dialog.get_delete_button().pressed.emit()
	assert_true(_dialog.get_confirm_dialog().visible)
	assert_eq(DirAccess.get_files_at(FOLDER).size(), 4, "asks first")
	_dialog.get_confirm_dialog().confirmed.emit()
	assert_eq(DirAccess.get_files_at(FOLDER).size(), 2)
	assert_eq(_dialog.get_list().item_count, 1)


func test_offer_waits_for_open_dialogs() -> void:
	_leave_copy("crashed", "")
	await _start()
	_files.show_message("Hello", "World")
	_autosave.get_store().stale_seconds = -1
	_autosave.call("_check_abandoned")
	assert_false(_dialog.visible)
	_files.get_message_dialog().hide()
	_autosave.call("_on_heartbeat")
	assert_true(_dialog.visible)


func test_recover_menu_says_when_there_is_nothing() -> void:
	await _start()
	(_main.get_node("UI/TopBar") as TopBar).press_item(TopBar.FileItem.RECOVER)
	assert_false(_dialog.visible)
	assert_true(_files.get_message_dialog().visible)
