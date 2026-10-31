extends GutTest
## Undoable layer commands: add, delete, move, rename.

var _map: MapData
var _stack: UndoStack


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(6, 5), HexLayout.new())
	_stack = UndoStack.new()


func _names() -> Array[String]:
	var result: Array[String] = []
	for layer: MapLayer in _map.get_layers():
		result.append(layer.name)
	return result


func _ids() -> Array[int]:
	var result: Array[int] = []
	for layer: MapLayer in _map.get_layers():
		result.append(layer.id)
	return result


func test_add_undo_redo_keeps_layer_id() -> void:
	var before: Array[String] = _names()
	var command := AddLayerCommand.new(_map, "Rivers", 2)
	assert_true(_stack.execute(command))
	var id: int = command.layer.id
	assert_eq(_map.layer_index(id), 2)
	_stack.undo()
	assert_eq(_names(), before)
	_stack.redo()
	assert_eq(_map.layer_index(id), 2, "same layer back at the same place")
	assert_eq(_stack.undo_description(), "Add layer \"Rivers\"")


func test_delete_and_undo_restores_cells_and_position() -> void:
	var details: int = _map.get_layers()[1].id
	_map.set_cell(details, Vector2i(1, 1), MapCell.new(&"forest", 1))
	var ids: Array[int] = _ids()
	assert_true(_stack.execute(RemoveLayerCommand.new(_map, details)))
	assert_null(_map.get_layer(details))
	_stack.undo()
	assert_eq(_ids(), ids)
	assert_true(_map.get_cell(details, Vector2i(1, 1)).equals(MapCell.new(&"forest", 1)))
	_stack.redo()
	assert_null(_map.get_layer(details))


func test_paint_history_survives_delete_and_undo() -> void:
	var base: int = _map.get_layers()[0].id
	_stack.execute(SetCellsCommand.paint(_map, base, [Vector2i(2, 2)] as Array[Vector2i], MapCell.new(&"water")))
	_stack.execute(RemoveLayerCommand.new(_map, base))
	_stack.undo()  # layer back
	_stack.undo()  # paint undone on the restored layer
	assert_null(_map.get_cell(base, Vector2i(2, 2)))
	_stack.redo()
	assert_eq(_map.get_cell(base, Vector2i(2, 2)).terrain_id, &"water")


func test_move_clamps_and_undoes() -> void:
	var bottom: int = _map.get_layers()[0].id
	var ids: Array[int] = _ids()
	assert_true(_stack.execute(MoveLayerCommand.new(_map, bottom, 99)))
	assert_eq(_map.layer_index(bottom), _map.layer_count() - 1)
	_stack.undo()
	assert_eq(_ids(), ids)


func test_noop_and_missing_layer_commands_are_empty() -> void:
	var bottom: int = _map.get_layers()[0].id
	assert_true(MoveLayerCommand.new(_map, bottom, 0).is_empty())
	assert_true(MoveLayerCommand.new(_map, 999, 0).is_empty())
	assert_true(RemoveLayerCommand.new(_map, 999).is_empty())
	assert_true(RenameLayerCommand.new(_map, bottom, "Base terrain").is_empty())
	assert_true(RenameLayerCommand.new(_map, 999, "X").is_empty())


func test_rename_undo_redo() -> void:
	var bottom: int = _map.get_layers()[0].id
	assert_true(_stack.execute(RenameLayerCommand.new(_map, bottom, "Ground")))
	assert_eq(_map.get_layer(bottom).name, "Ground")
	assert_eq(_stack.undo_description(), "Rename layer \"Base terrain\"")
	_stack.undo()
	assert_eq(_map.get_layer(bottom).name, "Base terrain")
	_stack.redo()
	assert_eq(_map.get_layer(bottom).name, "Ground")
