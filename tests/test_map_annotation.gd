extends GutTest
## MapAnnotation values and geometry, annotation storage on layers and maps, and
## SetAnnotationCommand undo/redo.

var _map: MapData
var _layer_id: int
var _hex := Vector2i(2, 1)


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(6, 4), HexLayout.new(HexLayout.HexOrientation.POINTY_TOP, Vector2(32, 32)))
	_layer_id = _map.get_layers()[5].id


# --- Values ---------------------------------------------------------------------------------

func test_text_is_trimmed_and_limited_and_size_clamped() -> void:
	var a := MapAnnotation.new("  Hill  ", MapAnnotation.Marker.NONE, Color.WHITE, 99.0)
	assert_eq(a.text, "Hill")
	assert_eq(a.size, MapAnnotation.MAX_SIZE)
	var long := MapAnnotation.new("x".repeat(500))
	assert_eq(long.text.length(), MapAnnotation.MAX_TEXT_LENGTH)
	assert_eq(MapAnnotation.new("a", MapAnnotation.Marker.NONE, Color.WHITE, 0.0).size, MapAnnotation.MIN_SIZE)


func test_empty_and_equality() -> void:
	assert_true(MapAnnotation.new(" ").is_empty())
	assert_false(MapAnnotation.new("", MapAnnotation.Marker.STAR).is_empty())
	var a := MapAnnotation.new("A", MapAnnotation.Marker.CIRCLE, Color.RED, 2.0)
	assert_true(a.equals(MapAnnotation.new("A", MapAnnotation.Marker.CIRCLE, Color.RED, 2.0)))
	assert_false(a.equals(MapAnnotation.new("A", MapAnnotation.Marker.CIRCLE, Color.BLUE, 2.0)))
	assert_false(a.equals(null))
	assert_true(MapAnnotation.same(null, null))
	assert_false(MapAnnotation.same(a, null))


func test_marker_names_round_trip() -> void:
	for marker: MapAnnotation.Marker in MapAnnotation.MARKER_NAMES:
		assert_eq(MapAnnotation.marker_from_name(MapAnnotation.MARKER_NAMES[marker]), marker)
	assert_eq(MapAnnotation.marker_from_name("moon"), -1)


func test_marker_shapes_fit_their_radius() -> void:
	for marker: MapAnnotation.Marker in MapAnnotation.MARKER_NAMES:
		var points: PackedVector2Array = MapAnnotation.marker_shape(marker, 10.0)
		if marker == MapAnnotation.Marker.NONE:
			assert_true(points.is_empty())
			continue
		assert_gte(points.size(), 3, MapAnnotation.MARKER_NAMES[marker])
		for point: Vector2 in points:
			assert_lte(point.length(), 10.0 + 0.001)


func test_text_sits_below_a_marker() -> void:
	var layout := _map.layout
	assert_eq(MapAnnotation.new("A").text_center_offset(layout), Vector2.ZERO)
	var with_marker := MapAnnotation.new("A", MapAnnotation.Marker.CIRCLE)
	var offset: Vector2 = with_marker.text_center_offset(layout)
	assert_eq(offset.x, 0.0)
	assert_gt(offset.y, with_marker.marker_radius(layout) + with_marker.text_height(layout) / 2.0)
	var big := MapAnnotation.new("A", MapAnnotation.Marker.CIRCLE, Color.WHITE, 2.0)
	assert_almost_eq(big.text_height(layout), with_marker.text_height(layout) * 2.0, 0.001)


# --- Storage --------------------------------------------------------------------------------

func test_map_stores_annotations_per_layer() -> void:
	watch_signals(_map)
	var a := MapAnnotation.new("Town")
	assert_true(_map.set_annotation(_layer_id, _hex, a))
	assert_signal_emitted_with_parameters(_map, "annotations_changed", [_layer_id, _hex])
	assert_eq(_map.get_annotation(_layer_id, _hex), a)
	assert_null(_map.get_annotation(_map.get_layers()[0].id, _hex), "other layers are separate")
	assert_eq(_map.get_layer(_layer_id).annotation_count(), 1)
	assert_true(_map.set_annotation(_layer_id, _hex, MapAnnotation.new("")), "empty removes")
	assert_null(_map.get_annotation(_layer_id, _hex))
	assert_eq(_map.get_layer(_layer_id).annotation_count(), 0)


func test_rejects_hexes_off_the_map_and_missing_layers() -> void:
	watch_signals(_map)
	assert_false(_map.set_annotation(_layer_id, Vector2i(-5, 0), MapAnnotation.new("A")))
	assert_false(_map.set_annotation(999, _hex, MapAnnotation.new("A")))
	assert_signal_not_emitted(_map, "annotations_changed")


func test_annotations_survive_layer_delete_and_undo() -> void:
	_map.set_annotation(_layer_id, _hex, MapAnnotation.new("Keep"))
	var command := RemoveLayerCommand.new(_map, _layer_id)
	command.do()
	command.undo()
	assert_eq(_map.get_annotation(_layer_id, _hex).text, "Keep")


func test_document_marks_annotation_edits_dirty() -> void:
	var document := MapDocument.new()
	document.attach(_map)
	_map.set_annotation(_layer_id, _hex, MapAnnotation.new("A"))
	assert_true(document.is_dirty)


# --- Command --------------------------------------------------------------------------------

func test_command_add_edit_delete_with_undo_redo() -> void:
	var stack := UndoStack.new()
	var first := MapAnnotation.new("A")
	var second := MapAnnotation.new("B", MapAnnotation.Marker.STAR)
	var add := SetAnnotationCommand.new(_map, _layer_id, _hex, first)
	assert_eq(add.get_description(), "Add label")
	assert_true(stack.execute(add))
	var edit := SetAnnotationCommand.new(_map, _layer_id, _hex, second)
	assert_eq(edit.get_description(), "Edit label")
	assert_true(stack.execute(edit))
	var delete := SetAnnotationCommand.new(_map, _layer_id, _hex, null)
	assert_eq(delete.get_description(), "Delete label")
	assert_true(stack.execute(delete))
	assert_null(_map.get_annotation(_layer_id, _hex))
	stack.undo()
	assert_eq(_map.get_annotation(_layer_id, _hex), second)
	stack.undo()
	assert_eq(_map.get_annotation(_layer_id, _hex), first)
	stack.undo()
	assert_null(_map.get_annotation(_layer_id, _hex))
	stack.redo()
	stack.redo()
	assert_eq(_map.get_annotation(_layer_id, _hex), second)


func test_command_without_change_is_empty() -> void:
	assert_true(SetAnnotationCommand.new(_map, _layer_id, _hex, null).is_empty(), "nothing to delete")
	_map.set_annotation(_layer_id, _hex, MapAnnotation.new("A"))
	assert_true(SetAnnotationCommand.new(_map, _layer_id, _hex, MapAnnotation.new("A")).is_empty())
	assert_true(SetAnnotationCommand.new(_map, 999, _hex, MapAnnotation.new("A")).is_empty())
	assert_true(SetAnnotationCommand.new(_map, _layer_id, Vector2i(50, 50), MapAnnotation.new("A")).is_empty())
