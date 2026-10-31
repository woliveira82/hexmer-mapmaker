class_name FillTool
## Flood fill: finds the connected region of matching hexes on one layer and builds the
## undoable command that fills it. No UI; the [EditorController] calls it.


## Returns the hexes connected to [param start] (through shared edges) on layer
## [param layer_id] whose terrain matches the start hex's (empty matches empty; variants are
## ignored). Stays inside the map, and inside [param limit] when it is not empty.
## Returns an empty array if [param start] is off the map, outside [param limit], or the
## layer is missing.
static func region(map: MapData, layer_id: int, start: Vector2i, limit: HexSelection = null) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var layer: MapLayer = map.get_layer(layer_id)
	var limited: bool = limit != null and not limit.is_empty()
	if layer == null or not map.grid.contains(start) or (limited and not limit.has(start)):
		return result
	var start_cell: MapCell = layer.get_cell(start)
	var target: StringName = start_cell.terrain_id if start_cell != null else &""
	var width: int = map.grid.width
	var height: int = map.grid.height
	# Visited flags indexed by even-r offset (row * width + col): much faster than a Dictionary.
	var visited := PackedByteArray()
	visited.resize(width * height)
	var start_offset: Vector2i = HexCoordinates.axial_to_even_r(start)
	visited[start_offset.y * width + start_offset.x] = 1
	result.append(start)
	# result doubles as the BFS queue: everything before [code]next[/code] has been expanded.
	var next: int = 0
	while next < result.size():
		var hex: Vector2i = result[next]
		next += 1
		for direction: Vector2i in HexCoordinates.DIRECTIONS:
			var neighbour: Vector2i = hex + direction
			# Inlined HexCoordinates.axial_to_even_r and HexGrid.contains (hot loop).
			var row: int = neighbour.y
			@warning_ignore("integer_division")
			var col: int = neighbour.x + (row + (row & 1)) / 2
			if row < 0 or row >= height or col < 0 or col >= width:
				continue
			var index: int = row * width + col
			if visited[index] != 0:
				continue
			visited[index] = 1
			if limited and not limit.has(neighbour):
				continue
			var cell: MapCell = layer.get_cell(neighbour)
			var cell_id: StringName = cell.terrain_id if cell != null else &""
			if cell_id == target:
				result.append(neighbour)
	return result


## Returns a command that fills the region around [param start] (see [method region]) with
## [param terrain_id], giving each hex a random variant in [0, [param variant_count]) from
## [param rng]. Empty if the layer is missing or locked, or the region already has that terrain.
static func fill(
	map: MapData, layer_id: int, start: Vector2i, terrain_id: StringName,
	variant_count: int, rng: RandomNumberGenerator, limit: HexSelection = null
) -> SetCellsCommand:
	var command := SetCellsCommand.new(map, layer_id, "Fill")
	var layer: MapLayer = map.get_layer(layer_id)
	if layer == null or layer.locked or terrain_id.is_empty():
		return command
	var start_cell: MapCell = layer.get_cell(start)
	if start_cell != null and start_cell.terrain_id == terrain_id:
		return command
	# Cells are immutable, so hexes with the same variant share one.
	var cells: Array[MapCell] = []
	for variant: int in maxi(variant_count, 1):
		cells.append(MapCell.new(terrain_id, variant))
	var last: int = cells.size() - 1
	for hex: Vector2i in region(map, layer_id, start, limit):
		var cell: MapCell = cells[rng.randi_range(0, last)] if last > 0 else cells[0]
		command.add_change(hex, layer.get_cell(hex), cell)
	return command
