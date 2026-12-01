extends GutTest
## Sprite pack sessions: the remembered pack list, loading each folder once, and importing
## packs through the main scene (File → Import Sprite Pack…), saving and reopening maps that
## use them, and missing packs on open.

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const ROOT: String = "user://test_sprite_pack_library"
const LIST: String = ROOT + "/packs.json"

var _main: Node2D


func before_each() -> void:
	_remove_dir(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT)


func after_all() -> void:
	_remove_dir(ROOT)


func _remove_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	for sub: String in DirAccess.get_directories_at(dir_path):
		_remove_dir(dir_path.path_join(sub))
	for file: String in DirAccess.get_files_at(dir_path):
		DirAccess.remove_absolute(dir_path.path_join(file))
	DirAccess.remove_absolute(dir_path)


## Creates a pack folder with solid-colour 8 × 8 sprites: {file_name: Color}.
func _make_pack(folder: String, sprites: Dictionary) -> String:
	var dir_path: String = ROOT.path_join(folder)
	DirAccess.make_dir_recursive_absolute(dir_path)
	for file_name: String in sprites:
		var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		image.fill(sprites[file_name])
		image.save_png(dir_path.path_join(file_name))
	return dir_path


func _start_main() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 12)
	_main.set("map_height", 8)
	_main.set("sprite_pack_list_path", LIST)
	add_child_autofree(_main)


func _controller() -> EditorController:
	return _main.get("_controller")


func _files() -> ProjectFiles:
	return _main.get_node("ProjectFiles")


func _palette_ids() -> Array[StringName]:
	var list: ItemList = _main.get_node("UI/TerrainPalette").find_child("TerrainList", true, false)
	var ids: Array[StringName] = []
	for index: int in list.item_count:
		ids.append(list.get_item_metadata(index))
	return ids


## Returns the sprite textures the terrain chunks draw.
func _textures_drawn() -> Dictionary:
	var renderer: TerrainRenderer = _main.get_node("TerrainRenderer")
	var textures: Dictionary = {}
	for chunk: TerrainChunk in renderer.get_chunks():
		for batch: TerrainChunk.Batch in chunk.build_batches():
			if batch.texture != null:
				textures[batch.texture] = true
	return textures


# --- SpritePackLibrary ----------------------------------------------------------------------

func test_import_remembers_the_folder() -> void:
	var path: String = _make_pack("a", {"oak_0.png": Color.GREEN})
	var library := SpritePackLibrary.new(TerrainRegistry.new(), LIST)
	var result := library.import_folder(path)
	assert_true(result.pack.ok(), result.pack.error)
	assert_eq(result.changes.added, [&"oak"] as Array[StringName])
	assert_eq(library.remembered(), [path] as Array[String])
	assert_true(library.is_loaded(path))
	var next_session := SpritePackLibrary.new(TerrainRegistry.new(), LIST)
	assert_eq(next_session.remembered(), [path] as Array[String], "the list file is read back")
	assert_false(next_session.is_loaded(path))
	var report := next_session.load_remembered()
	assert_true(report.changed)
	assert_false(report.has_problems())
	assert_true(next_session.is_loaded(path))


func test_failed_import_is_not_remembered() -> void:
	var library := SpritePackLibrary.new(TerrainRegistry.new(), LIST)
	var result := library.import_folder(ROOT.path_join("nowhere"))
	assert_false(result.pack.ok())
	assert_null(result.changes)
	assert_eq(library.remembered().size(), 0)
	assert_false(FileAccess.file_exists(LIST))


func test_ensure_loaded_applies_each_folder_once_and_reports_missing() -> void:
	var path: String = _make_pack("b", {"oak_0.png": Color.GREEN, "Bad Name.png": Color.RED})
	var registry := TerrainRegistry.new()
	var library := SpritePackLibrary.new(registry, LIST)
	var missing: String = ROOT.path_join("gone")
	var report := library.ensure_loaded([path, missing] as Array[String])
	assert_true(report.changed)
	assert_eq(report.missing, [missing] as Array[String])
	assert_eq(report.warnings.size(), 1)
	assert_string_contains(report.warnings[0], "b: ")
	assert_eq(library.loaded(), [path] as Array[String])
	assert_eq(library.remembered().size(), 0, "packs opened with a map are not remembered")
	var again := library.ensure_loaded([path] as Array[String])
	assert_false(again.changed, "already loaded")
	assert_false(again.has_problems())


func test_forget_and_broken_list_file() -> void:
	var path: String = _make_pack("c", {"oak_0.png": Color.GREEN})
	var library := SpritePackLibrary.new(TerrainRegistry.new(), LIST)
	library.import_folder(path)
	assert_true(library.forget(path))
	assert_false(library.forget(path))
	assert_eq(SpritePackLibrary.new(TerrainRegistry.new(), LIST).remembered().size(), 0)
	var file := FileAccess.open(LIST, FileAccess.WRITE)
	file.store_string("[1, 2")
	file.close()
	assert_eq(SpritePackLibrary.new(TerrainRegistry.new(), LIST).remembered().size(), 0,
		"a broken list means no remembered packs")


# --- Through the main scene ----------------------------------------------------------------

func test_menu_item_opens_the_folder_dialog() -> void:
	_start_main()
	var top_bar: TopBar = _main.get_node("UI/TopBar")
	var popup: PopupMenu = top_bar.get_file_popup()
	assert_ne(popup.get_item_index(TopBar.FileItem.IMPORT_SPRITE_PACK), -1)
	assert_not_null(popup.get_item_shortcut(popup.get_item_index(TopBar.FileItem.IMPORT_SPRITE_PACK)))
	var dialog: FileDialog = _files().get_pack_dialog()
	assert_eq(dialog.file_mode, FileDialog.FILE_MODE_OPEN_DIR)
	top_bar.press_item(TopBar.FileItem.IMPORT_SPRITE_PACK)
	assert_true(dialog.visible)
	dialog.hide()


func test_import_adds_terrains_reskins_and_redraws() -> void:
	_start_main()
	var grass_before: Dictionary = _textures_drawn()
	var path: String = _make_pack("fantasy", {
		"volcano_0.png": Color.RED, "grassland_0.png": Color.YELLOW,
	})
	_files().sprite_pack_folder_selected.emit(path)
	var registry: TerrainRegistry = _main.call("get_registry")
	assert_true(registry.has(&"volcano"))
	assert_eq(_palette_ids().back(), &"volcano", "palette lists the new terrain")
	assert_true(_palette_ids().has(&"grassland"))
	var drawn: Dictionary = _textures_drawn()
	assert_true(drawn.has(registry.get_definition(&"grassland").variants[0]),
		"the base layer's grassland now draws the pack sprite")
	for texture: Variant in grass_before:
		assert_false(drawn.has(texture), "old grassland sprites no longer drawn")
	var map: MapData = _controller().map
	assert_eq(map.sprite_packs, [path] as Array[String])
	assert_true(_files().document.is_dirty, "recording the pack is an unsaved change")
	var message: AcceptDialog = _files().get_message_dialog()
	assert_true(message.visible)
	assert_string_contains(message.dialog_text, "1 new terrains, 1 re-skinned")
	message.hide()
	_controller().active_terrain = &"volcano"
	_controller().active_tool = EditorController.Tool.PAINT
	_controller().primary_pressed(_controller().layout.hex_to_pixel(Vector2i(1, 1)))
	_controller().primary_released()
	assert_eq(map.get_cell(map.get_layers()[0].id, Vector2i(1, 1)).terrain_id, &"volcano")


func test_import_error_is_shown() -> void:
	_start_main()
	assert_false(_main.call("import_sprite_pack", ROOT.path_join("nowhere")))
	assert_string_contains(_files().get_message_dialog().dialog_text, "not found")
	assert_eq(_controller().map.sprite_packs.size(), 0)
	assert_false(_files().document.is_dirty)


func test_remembered_packs_load_at_start_and_go_into_new_maps() -> void:
	var path: String = _make_pack("kept", {"volcano_0.png": Color.RED})
	SpritePackLibrary.new(TerrainRegistry.new(), LIST).import_folder(path)
	_start_main()
	assert_true(_palette_ids().has(&"volcano"))
	assert_eq(_controller().map.sprite_packs, [path] as Array[String])


func test_save_reopen_in_a_new_session_loads_the_maps_packs() -> void:
	_start_main()
	var path: String = _make_pack("world_pack", {"volcano_0.png": Color.RED})
	_main.call("import_sprite_pack", path)
	_files().get_message_dialog().hide()
	_controller().active_terrain = &"volcano"
	_controller().active_tool = EditorController.Tool.PAINT
	_controller().primary_pressed(_controller().layout.hex_to_pixel(Vector2i(2, 2)))
	_controller().primary_released()
	var project: String = ROOT.path_join("world.hexmer")
	assert_true(_files().save_to(project))
	assert_eq(JSON.parse_string(FileAccess.get_file_as_string(project))["sprite_packs"], ["world_pack"],
		"stored relative to the project")
	_main.free()
	DirAccess.remove_absolute(LIST)  # A fresh install: the app doesn't remember the pack.

	_start_main()
	assert_false(_palette_ids().has(&"volcano"))
	assert_true(_files().open_path(project))
	assert_true(_palette_ids().has(&"volcano"), "the map's pack was loaded on open")
	assert_false(_files().get_message_dialog().visible, "no warnings")
	var registry: TerrainRegistry = _main.call("get_registry")
	assert_true(_textures_drawn().has(registry.get_definition(&"volcano").variants[0]))


func test_missing_pack_on_open_keeps_data_and_warns() -> void:
	_start_main()
	var path: String = _make_pack("lost", {"volcano_0.png": Color.RED})
	_main.call("import_sprite_pack", path)
	_files().get_message_dialog().hide()
	_controller().active_terrain = &"volcano"
	_controller().active_tool = EditorController.Tool.PAINT
	_controller().primary_pressed(_controller().layout.hex_to_pixel(Vector2i(2, 2)))
	_controller().primary_released()
	var project: String = ROOT.path_join("lost.hexmer")
	_files().save_to(project)
	var saved: String = FileAccess.get_file_as_string(project)
	_main.free()
	_remove_dir(path)
	DirAccess.remove_absolute(LIST)

	_start_main()
	assert_true(_files().open_path(project))
	var message: AcceptDialog = _files().get_message_dialog()
	assert_true(message.visible)
	assert_string_contains(message.dialog_text, "Sprite pack folders not found")
	assert_string_contains(message.dialog_text, "volcano")
	var map: MapData = _controller().map
	assert_eq(map.get_cell(map.get_layers()[0].id, Vector2i(2, 2)).terrain_id, &"volcano", "data kept")
	assert_true(_files().save_to(project))
	assert_eq(FileAccess.get_file_as_string(project), saved, "saved back unchanged")


# --- Reload / remove ------------------------------------------------------------------------

## A library over a registry whose base is one "grassland" terrain without sprites.
func _library_with_base() -> SpritePackLibrary:
	var library := SpritePackLibrary.new(TerrainRegistry.new(), LIST)
	library.base_loader = func(registry: TerrainRegistry) -> void:
		var grass := TerrainDefinition.new()
		grass.id = &"grassland"
		grass.color = Color.GREEN
		registry.register(grass)
	library.base_loader.call(library.get("_registry"))
	return library


func _registry_of(library: SpritePackLibrary) -> TerrainRegistry:
	return library.get("_registry")


func test_remove_undoes_reskins_and_drops_new_terrains() -> void:
	var library := _library_with_base()
	var first: String = _make_pack("first", {"grassland_0.png": Color.RED, "oak_0.png": Color.GREEN})
	var second: String = _make_pack("second", {"grassland_0.png": Color.BLUE, "grassland_1.png": Color.BLUE})
	library.import_folder(first)
	library.import_folder(second)
	var registry: TerrainRegistry = _registry_of(library)
	assert_eq(registry.get_definition(&"grassland").variants.size(), 2, "second pack wins")
	assert_true(library.remove(second))
	assert_eq(registry.get_definition(&"grassland").variants.size(), 1, "first pack's re-skin is back")
	assert_true(registry.has(&"oak"))
	assert_eq(library.remembered(), [first] as Array[String])
	assert_true(library.remove(first))
	assert_eq(registry.get_definition(&"grassland").variants.size(), 0, "base sprites are back")
	assert_false(registry.has(&"oak"))
	assert_eq(registry.ids(), [&"grassland"] as Array[StringName])
	assert_false(library.remove(first), "already removed")


func test_reload_picks_up_changes_and_keeps_load_order() -> void:
	var library := _library_with_base()
	var first: String = _make_pack("first", {"grassland_0.png": Color.RED})
	var second: String = _make_pack("second", {"grassland_0.png": Color.BLUE, "grassland_1.png": Color.BLUE})
	library.import_folder(first)
	library.import_folder(second)
	_make_pack("first", {"grassland_1.png": Color.RED, "grassland_2.png": Color.RED, "elm_0.png": Color.GREEN})
	var result := library.reload(first)
	assert_true(result.pack.ok())
	assert_eq(result.changes.added, [&"elm"] as Array[StringName])
	var registry: TerrainRegistry = _registry_of(library)
	assert_true(registry.has(&"elm"), "new file picked up")
	assert_eq(registry.get_definition(&"grassland").variants.size(), 2, "second pack still wins")
	assert_eq(library.loaded(), [first, second] as Array[String], "order kept")


func test_reload_of_a_deleted_folder_unloads_it() -> void:
	var library := _library_with_base()
	var path: String = _make_pack("gone_soon", {"oak_0.png": Color.GREEN})
	library.import_folder(path)
	_remove_dir(path)
	var result := library.reload(path)
	assert_false(result.pack.ok())
	assert_false(_registry_of(library).has(&"oak"))
	assert_false(library.is_loaded(path))
	assert_eq(library.remembered(), [path] as Array[String], "still remembered until removed")
	var info: SpritePackLibrary.PackInfo = library.pack_infos()[0]
	assert_eq(info.status, SpritePackLibrary.Status.MISSING)
	_make_pack("gone_soon", {"oak_0.png": Color.GREEN})
	assert_true(library.reload(path).pack.ok(), "comes back once the folder exists again")
	assert_true(_registry_of(library).has(&"oak"))


func test_reimporting_a_loaded_folder_reloads_it() -> void:
	var library := _library_with_base()
	var path: String = _make_pack("again", {"oak_0.png": Color.GREEN})
	library.import_folder(path)
	_make_pack("again", {"oak_1.png": Color.GREEN})
	var result := library.import_folder(path)
	assert_eq(_registry_of(library).get_definition(&"oak").variants.size(), 2)
	assert_eq(library.loaded(), [path] as Array[String])
	assert_not_null(result.changes)


func test_pack_infos() -> void:
	var library := _library_with_base()
	var kept: String = _make_pack("kept", {"oak_0.png": Color.GREEN, "elm_0.png": Color.GREEN})
	library.import_folder(kept)
	var from_map: String = _make_pack("from_map", {"ash_0.png": Color.GREEN})
	var lost: String = ROOT.path_join("lost")
	library.ensure_loaded([from_map, lost] as Array[String])
	var infos: Array[SpritePackLibrary.PackInfo] = library.pack_infos([from_map, lost] as Array[String])
	assert_eq(infos.size(), 3)
	assert_eq(infos[0].path, kept)
	assert_eq(infos[0].terrain_count, 2)
	assert_true(infos[0].remembered)
	assert_false(infos[0].in_map)
	assert_eq(infos[1].path, from_map)
	assert_true(infos[1].in_map)
	assert_false(infos[1].remembered)
	assert_eq(infos[2].status, SpritePackLibrary.Status.MISSING)
	assert_string_contains(infos[2].error, "not found")


# --- Sprite pack manager dialog -------------------------------------------------------------

func _dialog() -> SpritePackDialog:
	return _main.get_node("SpritePackDialog")


func test_manager_lists_packs_and_reloads() -> void:
	var path: String = _make_pack("listed", {"volcano_0.png": Color.RED})
	SpritePackLibrary.new(TerrainRegistry.new(), LIST).import_folder(path)
	_start_main()
	var top_bar: TopBar = _main.get_node("UI/TopBar")
	assert_ne(top_bar.get_file_popup().get_item_index(TopBar.FileItem.SPRITE_PACKS), -1)
	top_bar.press_item(TopBar.FileItem.SPRITE_PACKS)
	var dialog: SpritePackDialog = _dialog()
	assert_true(dialog.visible)
	assert_eq(dialog.row_count(), 1)
	assert_eq(dialog.row_text(0, SpritePackDialog.Column.NAME), "listed")
	assert_eq(dialog.row_text(0, SpritePackDialog.Column.TERRAINS), "1")
	assert_eq(dialog.row_text(0, SpritePackDialog.Column.USED_BY), "Library, This map")
	assert_eq(dialog.row_text(0, SpritePackDialog.Column.STATUS), "Loaded")
	assert_true(dialog.get_button("Reload").disabled, "nothing selected")
	assert_true(dialog.select_path(path))
	assert_false(dialog.get_button("Reload").disabled)
	_make_pack("listed", {"volcano_1.png": Color.RED, "ash_0.png": Color.GRAY})
	dialog.get_button("Reload").pressed.emit()
	assert_true(_palette_ids().has(&"ash"), "reloaded pack's new terrain is in the palette")
	assert_eq(dialog.row_text(0, SpritePackDialog.Column.TERRAINS), "2", "list refreshed")
	assert_eq(dialog.selected_path(), path, "selection kept")
	dialog.hide()


func test_manager_remove_after_confirmation() -> void:
	var path: String = _make_pack("doomed", {"volcano_0.png": Color.RED, "grassland_0.png": Color.YELLOW})
	_start_main()
	var registry: TerrainRegistry = _main.call("get_registry")
	var starter_grass: int = TerrainRegistry.create_starter().get_definition(&"grassland").variants.size()
	_main.call("import_sprite_pack", path)
	_files().get_message_dialog().hide()
	_controller().active_terrain = &"volcano"
	_controller().active_tool = EditorController.Tool.PAINT
	_controller().primary_pressed(_controller().layout.hex_to_pixel(Vector2i(1, 1)))
	_controller().primary_released()
	assert_true(_files().save_to(ROOT.path_join("doomed.hexmer")))
	_main.call("show_sprite_pack_dialog")
	var dialog: SpritePackDialog = _dialog()
	dialog.select_path(path)
	dialog.get_button("Remove…").pressed.emit()
	var confirm: ConfirmationDialog = dialog.get_confirm_dialog()
	assert_true(confirm.visible)
	assert_true(registry.has(&"volcano"), "nothing removed before confirming")
	confirm.confirmed.emit()
	confirm.hide()
	assert_false(registry.has(&"volcano"))
	assert_false(_palette_ids().has(&"volcano"))
	assert_eq(registry.get_definition(&"grassland").variants.size(), starter_grass, "re-skin undone")
	assert_ne(_controller().active_terrain, &"volcano", "active terrain moved off the removed one")
	var map: MapData = _controller().map
	assert_eq(map.sprite_packs.size(), 0)
	assert_true(_files().document.is_dirty)
	assert_eq(map.get_cell(map.get_layers()[0].id, Vector2i(1, 1)).terrain_id, &"volcano", "data kept")
	assert_eq(dialog.row_count(), 0)
	assert_eq(SpritePackLibrary.new(TerrainRegistry.new(), LIST).remembered().size(), 0, "forgotten")
	dialog.hide()


func test_manager_cancel_keeps_the_pack() -> void:
	var path: String = _make_pack("safe", {"volcano_0.png": Color.RED})
	_start_main()
	_main.call("import_sprite_pack", path)
	_files().get_message_dialog().hide()
	_main.call("show_sprite_pack_dialog")
	_dialog().ask_remove(path)
	_dialog().get_confirm_dialog().canceled.emit()
	_dialog().get_confirm_dialog().hide()
	assert_true(_palette_ids().has(&"volcano"))
	assert_eq(_controller().map.sprite_packs, [path] as Array[String])
	_dialog().hide()
