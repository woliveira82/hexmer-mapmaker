extends GutTest
## Select tool through the editor controller: click, drag rectangle, add/subtract, and
## the highlight's outlines.

const M := HexSelection.Mode

var _controller: EditorController
var _map: MapData


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(12, 10), HexLayout.new())
	_controller = EditorController.new(_map, TerrainRegistry.create_starter())


func _pos_offset(col: int, row: int) -> Vector2:
	return _map.layout.hex_to_pixel(HexCoordinates.even_r_to_axial(Vector2i(col, row)))


func _drag(from: Vector2, to: Vector2, mode: HexSelection.Mode = M.REPLACE) -> void:
	_controller.primary_pressed(from, mode)
	_controller.primary_dragged(to)
	_controller.primary_released()


func _offset_set(hexes: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for hex: Vector2i in hexes:
		result.append(HexCoordinates.axial_to_even_r(hex))
	result.sort()
	return result


func _rect_offsets(rect: Rect2i) -> Array[Vector2i]:
	return _offset_set(_map.grid.cells_in_offset_rect(rect))


func test_click_selects_one_hex() -> void:
	_drag(_pos_offset(3, 4), _pos_offset(3, 4))
	assert_eq(_offset_set(_controller.selection.hexes()), [Vector2i(3, 4)] as Array[Vector2i])


func test_drag_selects_offset_rectangle_with_preview() -> void:
	watch_signals(_controller)
	_controller.primary_pressed(_pos_offset(6, 5))
	_controller.primary_dragged(_pos_offset(2, 2))
	assert_true(_controller.is_selecting())
	assert_true(_controller.selection.is_empty(), "applied on release, not while dragging")
	assert_signal_emitted_with_parameters(_controller, "selection_preview_changed", [Rect2i(2, 2, 5, 4), M.REPLACE, true])
	_controller.primary_released()
	assert_false(_controller.is_selecting())
	assert_signal_emitted_with_parameters(_controller, "selection_preview_changed", [Rect2i(), M.REPLACE, false])
	assert_eq(_offset_set(_controller.selection.hexes()), _rect_offsets(Rect2i(2, 2, 5, 4)))
	assert_signal_emit_count(_controller, "selection_changed", 1)


func test_add_and_subtract_rectangles() -> void:
	_drag(_pos_offset(0, 0), _pos_offset(1, 1))
	_drag(_pos_offset(5, 5), _pos_offset(5, 5), M.ADD)
	assert_eq(_controller.selection.size(), 5, "group of separate hexes")
	_drag(_pos_offset(1, 0), _pos_offset(1, 1), M.SUBTRACT)
	assert_eq(_offset_set(_controller.selection.hexes()), [Vector2i(0, 0), Vector2i(0, 1), Vector2i(5, 5)] as Array[Vector2i])


func test_drag_off_map_is_clipped() -> void:
	_drag(_pos_offset(9, 7), _pos_offset(40, 30))
	assert_eq(_offset_set(_controller.selection.hexes()), _rect_offsets(Rect2i(9, 7, 3, 3)))
	_drag(_pos_offset(-5, -5), _pos_offset(-1, -1))
	assert_true(_controller.selection.is_empty(), "replacing with an off-map rectangle clears")


func test_clear_cancels_drag() -> void:
	_drag(_pos_offset(1, 1), _pos_offset(2, 2))
	_controller.primary_pressed(_pos_offset(5, 5))
	_controller.primary_dragged(_pos_offset(8, 8))
	_controller.clear_selection()
	assert_false(_controller.is_selecting())
	_controller.primary_released()
	assert_true(_controller.selection.is_empty())


func test_switching_tool_mid_drag_applies_it() -> void:
	_controller.primary_pressed(_pos_offset(1, 1))
	_controller.primary_dragged(_pos_offset(2, 1))
	_controller.active_tool = EditorController.Tool.PAINT
	assert_eq(_controller.selection.size(), 2)


func test_selection_is_not_an_undo_step_and_survives_painting() -> void:
	_drag(_pos_offset(1, 1), _pos_offset(3, 3))
	assert_false(_controller.undo_stack.can_undo())
	_controller.active_tool = EditorController.Tool.PAINT
	_controller.active_terrain = &"water"
	_controller.primary_pressed(_pos_offset(6, 6))
	_controller.primary_released()
	assert_eq(_controller.selection.size(), 9)


func test_highlight_outlines_selection_and_preview() -> void:
	var highlight := HexHighlight.new()
	add_child_autofree(highlight)
	highlight.layout = _map.layout
	_controller.select(Vector2i(2, 2))
	highlight.set_selection(_controller.selection)
	assert_eq(highlight.get_segment_counts(), Vector2i(6, 0))
	highlight.set_preview(Rect2i(0, 0, 2, 1), M.SUBTRACT, true)
	assert_eq(highlight.get_segment_counts(), Vector2i(6, 10))
	highlight.set_preview(Rect2i(), M.REPLACE, false)
	assert_eq(highlight.get_segment_counts(), Vector2i(6, 0))
