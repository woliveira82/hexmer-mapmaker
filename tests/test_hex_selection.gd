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
	var selection := HexSelection.new(12, 10)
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
		var selection := HexSelection.new(12, 10)
		selection.apply(_hexes([Vector2i(2, 3)]), M.REPLACE)
		var corners: PackedVector2Array = layout.polygon_corners(Vector2i(2, 3))
		var expected := PackedVector2Array()
		for i: int in 6:
			expected.append(corners[i])
			expected.append(corners[(i + 1) % 6])
		assert_eq(_segment_set(selection.outline(layout)), _segment_set(expected))


func test_outline_skips_shared_edges_and_keeps_holes() -> void:
	var layout := HexLayout.new()
	var selection := HexSelection.new(12, 10)
	selection.apply(_hexes([Vector2i(0, 0), Vector2i(1, 0)]), M.REPLACE)
	assert_eq(selection.outline(layout).size() / 2, 10, "two neighbours share one edge")
	selection.apply(HexCoordinates.neighbors(Vector2i(5, 5)), M.REPLACE)
	assert_eq(selection.outline(layout).size() / 2, 24, "ring: 18 outer + 6 inner edges")


func test_rect_outline_matches_generic_outline() -> void:
	var grid := HexGrid.new(20, 20)
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var layout := HexLayout.new(orientation, Vector2(12.0, 12.0))
		for rect: Rect2i in [Rect2i(3, 2, 5, 4), Rect2i(4, 5, 1, 6), Rect2i(1, 1, 7, 1), Rect2i(0, 0, 2, 2), Rect2i(0, 0, 20, 20)]:
			var selection := HexSelection.new(20, 20)
			selection.apply(grid.cells_in_offset_rect(rect), M.REPLACE)
			assert_eq(_segment_set(HexSelection.offset_rect_outline(rect, layout)), _segment_set(selection.outline(layout)), str(rect))
	assert_true(HexSelection.offset_rect_outline(Rect2i(), HexLayout.new()).is_empty())


## Every edge of a selected hex whose neighbour is unselected, checked hex by hex.
func _brute_outline(selection: HexSelection, layout: HexLayout) -> PackedVector2Array:
	var segments := PackedVector2Array()
	var neighbours: Array[Vector2i] = HexSelection.edge_neighbour_offsets(layout)
	for hex: Vector2i in selection.hexes():
		var corners: PackedVector2Array = layout.polygon_corners(hex)
		for i: int in 6:
			if not selection.has(hex + neighbours[i]):
				segments.append(corners[i])
				segments.append(corners[(i + 1) % 6])
	return segments


func test_outline_shortcut_for_full_rows_matches_brute_force() -> void:
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var layout := HexLayout.new(orientation, Vector2(10.0, 10.0))
		var selection := HexSelection.new(9, 12)
		selection.apply_offset_rect(Rect2i(0, 0, 9, 12), M.REPLACE)
		selection.apply_offset_rect(Rect2i(3, 5, 2, 2), M.SUBTRACT)  # hole among full rows
		selection.apply(_hexes([HexCoordinates.even_r_to_axial(Vector2i(0, 9))]), M.SUBTRACT)  # notch on the edge
		assert_eq(_segment_set(selection.outline(layout)), _segment_set(_brute_outline(selection, layout)))


func test_rect_apply_matches_hex_apply_and_clips() -> void:
	var grid := HexGrid.new(10, 8)
	var by_rect := HexSelection.new(10, 8)
	var by_hexes := HexSelection.new(10, 8)
	assert_true(by_rect.apply_offset_rect(Rect2i(-3, 2, 6, 40), M.REPLACE))
	by_hexes.apply(grid.cells_in_offset_rect(Rect2i(0, 2, 3, 6)), M.REPLACE)
	assert_eq(by_rect.get_mask(), by_hexes.get_mask())
	assert_eq(by_rect.size(), 18)
	assert_false(by_rect.apply_offset_rect(Rect2i(0, 2, 2, 2), M.ADD), "already selected")
	assert_true(by_rect.apply_offset_rect(Rect2i(0, 2, 2, 2), M.SUBTRACT))
	assert_eq(by_rect.size(), 14)
	assert_false(by_rect.apply_offset_rect(Rect2i(50, 50, 3, 3), M.ADD), "off the map")
	assert_true(by_rect.apply(_hexes([Vector2i(-9, -9)]), M.REPLACE), "off-map hexes ignored: selection cleared")
	assert_true(by_rect.is_empty())


func test_mask_is_a_copy() -> void:
	var selection := HexSelection.new(4, 4)
	var mask: PackedByteArray = selection.get_mask()
	selection.apply_offset_rect(Rect2i(0, 0, 2, 2), M.REPLACE)
	assert_eq(mask.count(1), 0)


func test_even_q_rectangles_and_outlines() -> void:
	var type := HexCoordinates.OffsetType.EVEN_Q
	var layout := HexLayout.new(HexLayout.HexOrientation.FLAT_TOP, Vector2(10, 10))
	var grid := HexGrid.new(12, 10, type)
	for rect: Rect2i in [Rect2i(2, 1, 5, 4), Rect2i(3, 3, 1, 1), Rect2i(0, 0, 12, 10), Rect2i(1, 2, 4, 1)]:
		var a: Vector2i = grid.to_axial(rect.position)
		var b: Vector2i = grid.to_axial(rect.end - Vector2i.ONE)
		assert_eq(HexSelection.offset_rect_between(a, b, type), rect)
		var selection := HexSelection.new(12, 10, type)
		selection.apply_offset_rect(rect, HexSelection.Mode.REPLACE)
		assert_eq(selection.hexes(), grid.cells_in_offset_rect(rect))
		assert_eq(selection.first(), a)
		var brute: int = 0
		for hex: Vector2i in selection.hexes():
			for neighbor: Vector2i in HexCoordinates.neighbors(hex):
				brute += int(not selection.has(neighbor))
		assert_eq(selection.outline(layout).size(), brute * 2, str(rect))
		assert_eq(_segment_set(HexSelection.offset_rect_outline(rect, layout, type)), _segment_set(selection.outline(layout)), str(rect))
