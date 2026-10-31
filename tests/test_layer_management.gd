extends GutTest
## Layer management through the editor controller: active layer, add/delete/move/rename,
## hide/lock, and their effect on painting.

var _controller: EditorController
var _map: MapData


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(8, 6), HexLayout.new())
	_controller = EditorController.new(_map, TerrainRegistry.create_starter())


func _layer_id(index: int) -> int:
	return _map.get_layers()[index].id


func _paint_at(hex: Vector2i) -> void:
	_controller.active_tool = EditorController.Tool.PAINT
	_controller.active_terrain = &"water"
	_controller.primary_pressed(_map.layout.hex_to_pixel(hex))
	_controller.primary_released()


func test_add_goes_above_active_and_becomes_active() -> void:
	_controller.active_layer_id = _layer_id(1)
	watch_signals(_controller)
	var layer: MapLayer = _controller.add_layer()
	assert_eq(_map.layer_index(layer.id), 2)
	assert_eq(_controller.active_layer_id, layer.id)
	assert_signal_emitted_with_parameters(_controller, "active_layer_changed", [layer.id])
	assert_eq(layer.name, "Layer 7", "six default layers")
	assert_eq(_controller.add_layer().name, "Layer 8")
	assert_eq(_controller.add_layer("  Rivers ").name, "Rivers")


func test_undoing_add_falls_back_to_layer_below() -> void:
	_controller.active_layer_id = _layer_id(1)
	var below: int = _layer_id(1)
	_controller.add_layer()
	_controller.undo()
	assert_eq(_controller.active_layer_id, below)


func test_deleting_active_layer_activates_the_one_below() -> void:
	var below: int = _layer_id(2)
	_controller.active_layer_id = _layer_id(3)
	assert_true(_controller.delete_layer(_layer_id(3)))
	assert_eq(_controller.active_layer_id, below)
	_controller.active_layer_id = _layer_id(0)
	assert_true(_controller.delete_layer(_layer_id(0)))
	assert_eq(_controller.active_layer_id, _layer_id(0), "bottom deleted: new bottom is active")


func test_last_layer_cannot_be_deleted() -> void:
	while _map.layer_count() > 1:
		assert_true(_controller.delete_layer(_layer_id(0)))
	assert_false(_controller.delete_layer(_layer_id(0)))
	assert_eq(_map.layer_count(), 1)
	assert_eq(_controller.active_layer_id, _layer_id(0))


func test_delete_undo_restores_layer_but_keeps_active() -> void:
	var deleted: int = _layer_id(4)
	_controller.delete_layer(deleted)
	_controller.undo()
	assert_eq(_map.layer_index(deleted), 4)
	assert_eq(_controller.active_layer_id, _layer_id(0))


func test_move_and_rename_are_undoable() -> void:
	var bottom: int = _layer_id(0)
	assert_true(_controller.move_layer(bottom, 3))
	assert_eq(_map.layer_index(bottom), 3)
	assert_true(_controller.rename_layer(bottom, " Ground "))
	assert_eq(_map.get_layer(bottom).name, "Ground")
	assert_false(_controller.rename_layer(bottom, "   "), "blank names refused")
	assert_false(_controller.rename_layer(bottom, "Ground"), "same name is not an edit")
	_controller.undo()
	_controller.undo()
	assert_eq(_map.layer_index(bottom), 0)
	assert_eq(_map.get_layer(bottom).name, "Base terrain")


func test_active_layer_follows_moves() -> void:
	var active: int = _layer_id(2)
	_controller.active_layer_id = active
	_controller.move_layer(active, 5)
	_controller.delete_layer(active)
	assert_eq(_controller.active_layer_id, _layer_id(4), "neighbour of its new position")


func test_hide_and_lock_are_not_undo_steps() -> void:
	var id: int = _layer_id(0)
	assert_true(_controller.set_layer_visible(id, false))
	assert_true(_controller.set_layer_locked(id, true))
	assert_false(_map.get_layer(id).visible)
	assert_true(_map.get_layer(id).locked)
	assert_false(_controller.undo_stack.can_undo())


func test_paint_targets_active_layer_only() -> void:
	var details: int = _layer_id(1)
	_controller.active_layer_id = details
	_paint_at(Vector2i(2, 2))
	assert_eq(_map.get_cell(details, Vector2i(2, 2)).terrain_id, &"water")
	assert_null(_map.get_cell(_layer_id(0), Vector2i(2, 2)))


func test_hidden_or_locked_layer_is_not_painted() -> void:
	var id: int = _layer_id(0)
	_controller.set_layer_visible(id, false)
	assert_false(_controller.can_edit_active_layer())
	_paint_at(Vector2i(1, 1))
	assert_null(_map.get_cell(id, Vector2i(1, 1)))
	_controller.set_layer_visible(id, true)
	_controller.set_layer_locked(id, true)
	_paint_at(Vector2i(1, 1))
	assert_null(_map.get_cell(id, Vector2i(1, 1)))
	assert_false(_controller.undo_stack.can_undo())


func test_set_map_resets_active_layer_and_stops_watching_old_map() -> void:
	var old_map: MapData = _map
	_controller.active_layer_id = _layer_id(3)
	_map = MapData.create_default(HexGrid.new(4, 4), HexLayout.new())
	_controller.set_map(_map)
	assert_eq(_controller.active_layer_id, _layer_id(0))
	old_map.remove_layer(old_map.get_layers()[0].id)
	assert_eq(_controller.active_layer_id, _layer_id(0), "old map's changes are ignored")
