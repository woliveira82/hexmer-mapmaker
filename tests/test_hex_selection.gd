extends GutTest
## HexSelection: set operations, offset rectangles and outline geometry.

const ORIENTATIONS: Array[HexLayout.HexOrientation] = [
	HexLayout.HexOrientation.POINTY_TOP, HexLayout.HexOrientation.FLAT_TOP,
]
const M := HexSelection.Mode


func _hexes(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(list)
	return result


func _sorted(list: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = list.duplicate()
	result.sort()
	return result


## Order-independent set of segments, endpoints rounded so float noise doesn't matter.
func _segment_set(segments: PackedVector2Array) -> Dictionary:
	var result: Dictionary = {}
	for i: int in range(0, segments.size(), 2):
		var a: String = str(segments[i].snapped(Vector2(0.01, 0.01)))
		var b: String = str(segments[i + 1].snapped(Vector2(0.01, 0.01)))
		result["%s|%s" % ([a, b] if a < b else [b, a])] = true
	return result


func test_apply_modes_and_change_flags() -> void:
	var selection := HexSelection.new()
	assert_true(selection.apply(_hexes([Vector2i(0, 0), Vector2i(1, 0)]), M.REPLACE))
	assert_false(selection.apply(_hexes([Vector2i(1, 0), Vector2i(0, 0)]), M.REPLACE), "same set")
	assert_true(selection.apply(_hexes([Vector2i(2, 0)]), M.ADD))
	assert_false(selection.apply(_hexes([Vector2i(2, 0)]), M.ADD), "already selected")
	assert_eq(selection.size(), 3)
	assert_true(selection.apply(_hexes([Vector2i(0, 0), Vector2i(9, 9)]), M.SUBTRACT))
	assert_false(selection.apply(_hexes([Vector2i(9, 9)]), M.SUBTRACT), "nothing to remove")
	assert_eq(_sorted(selection.hexes()), _hexes([Vector2i(1, 0), Vector2i(2, 0)]))
	assert_true(selection.apply(_hexes([Vector2i(5, 5)]), M.REPLACE))
	assert_eq(selection.first(), Vector2i(5, 5))
	assert_true(selection.clear())
	assert_false(selection.clear())
	assert_true(selection.is_empty())


func test_offset_rect_between_is_inclusive_and_order_independent() -> void:
	var a: Vector2i = HexCoordinates.even_r_to_axial(Vector2i(4, 1))
	var b: Vector2i = HexCoordinates.even_r_to_axial(Vector2i(2, 3))
	assert_eq(HexSelection.offset_rect_between(a, b), Rect2i(2, 1, 3, 3))
	assert_eq(HexSelection.offset_rect_between(b, a), Rect2i(2, 1, 3, 3))
	assert_eq(HexSelection.offset_rect_between(a, a), Rect2i(4, 1, 1, 1))


func test_edge_offsets_are_the_six_neighbours() -> void:
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var layout := HexLayout.new(orientation, Vector2(10.0, 10.0), Vector2(3.0, -7.0))
		assert_eq(_sorted(HexSelection.edge_neighbour_offsets(layout)), _sorted(HexCoordinates.neighbors(Vector2i.ZERO)))


func test_single_hex_outline_is_its_polygon() -> void:
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var layout := HexLayout.new(orientation, Vector2(16.0, 16.0))
		var selection := HexSelection.new()
		selection.apply(_hexes([Vector2i(2, -1)]), M.REPLACE)
		var corners: PackedVector2Array = layout.polygon_corners(Vector2i(2, -1))
		var expected := PackedVector2Array()
		for i: int in 6:
			expected.append(corners[i])
			expected.append(corners[(i + 1) % 6])
		assert_eq(_segment_set(selection.outline(layout)), _segment_set(expected))


func test_outline_skips_shared_edges_and_keeps_holes() -> void:
	var layout := HexLayout.new()
	var selection := HexSelection.new()
	selection.apply(_hexes([Vector2i(0, 0), Vector2i(1, 0)]), M.REPLACE)
	assert_eq(selection.outline(layout).size() / 2, 10, "two neighbours share one edge")
	selection.apply(HexCoordinates.neighbors(Vector2i.ZERO), M.REPLACE)
	assert_eq(selection.outline(layout).size() / 2, 24, "ring: 18 outer + 6 inner edges")


func test_rect_outline_matches_generic_outline() -> void:
	var grid := HexGrid.new(20, 20)
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var layout := HexLayout.new(orientation, Vector2(12.0, 12.0))
		for rect: Rect2i in [Rect2i(3, 2, 5, 4), Rect2i(4, 5, 1, 6), Rect2i(1, 1, 7, 1), Rect2i(0, 0, 2, 2)]:
			var selection := HexSelection.new()
			selection.apply(grid.cells_in_offset_rect(rect), M.REPLACE)
			assert_eq(_segment_set(HexSelection.offset_rect_outline(rect, layout)), _segment_set(selection.outline(layout)), str(rect))
	assert_true(HexSelection.offset_rect_outline(Rect2i(), HexLayout.new()).is_empty())
