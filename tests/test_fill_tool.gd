extends GutTest
## Flood fill: region finding, selection limits, undo, and the Fill tool in the controller.

var _map: MapData
var _base: int
var _controller: EditorController


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(10, 8), HexLayout.new())
	_base = _map.get_layers()[0].id
	_controller = EditorController.new(_map, TerrainRegistry.create_starter())
	_controller.rng.seed = 3


func _at(col: int, row: int) -> Vector2i:
	return HexCoordinates.even_r_to_axial(Vector2i(col, row))


func _paint(hexes: Array[Vector2i], terrain: StringName) -> void:
	var cells: Dictionary[Vector2i, MapCell] = {}
	for hex: Vector2i in hexes:
		cells[hex] = MapCell.new(terrain)
	_map.set_cells(_base, cells)


## A vertical wall of water at column 4 splits the map into left (cols 0-3) and right.
func _wall() -> void:
	var wall: Array[Vector2i] = []
	for row: int in 8:
		wall.append(_at(4, row))
	_paint(wall, &"water")


func _count(terrain: StringName) -> int:
	var count: int = 0
	var layer: MapLayer = _map.get_layer(_base)
	for hex: Vector2i in layer.used_hexes():
		if layer.get_cell(hex).terrain_id == terrain:
			count += 1
	return count


func _fill_click(hex: Vector2i) -> void:
	_controller.active_tool = EditorController.Tool.FILL
	_controller.primary_pressed(_map.layout.hex_to_pixel(hex))
	_controller.primary_released()


func test_empty_layer_region_is_whole_map() -> void:
	assert_eq(FillTool.region(_map, _base, _at(3, 3)).size(), 80)


func test_region_stops_at_other_terrain() -> void:
	_wall()
	assert_eq(FillTool.region(_map, _base, _at(0, 0)).size(), 32, "4 empty columns on the left")
	assert_eq(FillTool.region(_map, _base, _at(9, 7)).size(), 40, "5 empty columns on the right")
	assert_eq(FillTool.region(_map, _base, _at(4, 2)).size(), 8, "the wall itself")


func test_region_ignores_variants() -> void:
	var cells: Dictionary[Vector2i, MapCell] = {_at(0, 0): MapCell.new(&"forest", 0), _at(1, 0): MapCell.new(&"forest", 1)}
	_map.set_cells(_base, cells)
	assert_eq(FillTool.region(_map, _base, _at(0, 0)).size(), 2)


func test_region_respects_selection_and_bounds() -> void:
	var selection := HexSelection.new(10, 8)
	selection.apply(_map.grid.cells_in_offset_rect(Rect2i(1, 1, 3, 2)), HexSelection.Mode.REPLACE)
	assert_eq(FillTool.region(_map, _base, _at(2, 1), selection).size(), 6)
	assert_true(FillTool.region(_map, _base, _at(8, 6), selection).is_empty(), "start outside the selection")
	assert_true(FillTool.region(_map, _base, _at(-3, 0)).is_empty(), "start off the map")
	assert_true(FillTool.region(_map, 999, _at(0, 0)).is_empty(), "missing layer")


func test_fill_tool_is_one_undo_step() -> void:
	_wall()
	_controller.active_terrain = &"desert"
	_fill_click(_at(1, 1))
	assert_eq(_count(&"desert"), 32)
	assert_eq(_count(&"water"), 8, "wall untouched")
	assert_eq(_controller.undo_stack.undo_description(), "Fill 32 hexes")
	_controller.undo()
	assert_eq(_count(&"desert"), 0)
	assert_eq(_map.get_layer(_base).cell_count(), 8)
	_controller.redo()
	assert_eq(_count(&"desert"), 32)


func test_fill_replaces_matching_terrain_and_uses_variants() -> void:
	_map.fill_layer(_base, MapCell.new(&"grassland"))
	_controller.active_terrain = &"snow"
	_fill_click(_at(5, 5))
	assert_eq(_count(&"snow"), 80)
	var variants: Dictionary = {}
	for hex: Vector2i in _map.grid.cells():
		variants[_map.get_cell(_base, hex).variant] = true
	assert_eq(variants.size(), 2, "both snow sprite variants used")


func test_fill_with_same_terrain_does_nothing() -> void:
	_map.fill_layer(_base, MapCell.new(&"grassland", 1))
	_controller.active_terrain = &"grassland"
	_fill_click(_at(2, 2))
	assert_false(_controller.undo_stack.can_undo())
	assert_eq(_map.get_cell(_base, _at(2, 2)).variant, 1, "variants kept")


func test_fill_stays_inside_selection() -> void:
	_controller.select_rect(_at(0, 0), _at(2, 2), HexSelection.Mode.REPLACE)
	_controller.active_terrain = &"water"
	_fill_click(_at(1, 1))
	assert_eq(_count(&"water"), 9)
	assert_eq(_controller.selection.size(), 9, "selection kept")
	_controller.active_terrain = &"forest"
	_fill_click(_at(7, 7))
	assert_eq(_count(&"forest"), 0, "click outside the selection does nothing")


func test_fill_skips_locked_hidden_and_other_layers() -> void:
	var details: int = _map.get_layers()[1].id
	_controller.active_layer_id = details
	_controller.active_terrain = &"forest"
	_fill_click(_at(0, 0))
	assert_eq(_map.get_layer(details).cell_count(), 80)
	assert_eq(_map.get_layer(_base).cell_count(), 0, "other layers untouched")
	_controller.undo()
	_controller.set_layer_locked(details, true)
	_fill_click(_at(0, 0))
	_controller.set_layer_locked(details, false)
	_controller.set_layer_visible(details, false)
	_fill_click(_at(0, 0))
	assert_eq(_map.get_layer(details).cell_count(), 0)
	assert_true(FillTool.fill(_map, details, _at(0, 0), &"forest", 1, RandomNumberGenerator.new()).get_hexes().size() == 80,
		"hidden is editor policy; the command itself only refuses locked layers")


func test_even_q_region_matches_a_plain_flood_fill() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var grid := HexGrid.new(23, 17, HexCoordinates.OffsetType.EVEN_Q)
	var map := MapData.new(grid, HexLayout.new(HexLayout.HexOrientation.FLAT_TOP, Vector2(10, 10)))
	var layer_id: int = map.add_layer("Base").id
	for round: int in 12:
		var cells: Dictionary[Vector2i, MapCell] = {}
		for hex: Vector2i in grid.cells():
			cells[hex] = MapCell.new(&"water") if rng.randf() < 0.42 else null
		map.set_cells(layer_id, cells)
		var start: Vector2i = grid.hex_at(rng.randi_range(0, grid.cell_count() - 1))
		var expected: Dictionary[int, bool] = {grid.index_of(start): true}
		var queue: Array[Vector2i] = [start]
		while not queue.is_empty():
			for neighbor: Vector2i in HexCoordinates.neighbors(queue.pop_back()):
				var index: int = grid.index_of(neighbor)
				if index >= 0 and not expected.has(index) and (cells[neighbor] == null) == (cells[start] == null):
					expected[index] = true
					queue.append(neighbor)
		var region: PackedInt32Array = FillTool.region(map, layer_id, start)
		region.sort()
		var wanted := PackedInt32Array(expected.keys())
		wanted.sort()
		assert_eq(region, wanted, "round %d" % round)
