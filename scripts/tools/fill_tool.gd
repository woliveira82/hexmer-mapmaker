class_name FillTool
## Flood fill: finds the connected region of matching hexes on one layer and builds the
## undoable command that fills it. No UI; the [EditorController] calls it.
## Works on grid indices and cell codes (see [MapLayer]) with a scanline fill: each row run
## is found in one sweep and only the rows above and below are scanned for new runs.


## Returns the grid indices (see [method HexGrid.index_of]) of the hexes connected to
## [param start] (through shared edges) on layer [param layer_id] whose terrain matches the
## start hex's (empty matches empty; variants are ignored). Stays inside the map, and inside
## [param limit] when it is not empty. Empty if [param start] is off the map, outside
## [param limit], or the layer is missing.
static func region(map: MapData, layer_id: int, start: Vector2i, limit: HexSelection = null) -> PackedInt32Array:
	var result := PackedInt32Array()
	var layer: MapLayer = map.get_layer(layer_id)
	var start_index: int = map.grid.index_of(start)
	var limited: bool = limit != null and not limit.is_empty()
	if layer == null or start_index < 0 or (limited and not limit.has(start)):
		return result
	var width: int = map.grid.width
	var height: int = map.grid.height
	var codes: PackedInt32Array = layer.get_codes()
	var target: int = codes[start_index] >> MapCell.VARIANT_BITS
	# 1 = visited or outside the selection; such hexes never match.
	var blocked := PackedByteArray()
	blocked.resize(width * height)
	if limited:
		var selected: PackedByteArray = limit.get_mask()
		for index: int in blocked.size():
			blocked[index] = 1 - selected[index]
	var seeds := PackedInt32Array([start_index])
	while not seeds.is_empty():
		var seed: int = seeds[seeds.size() - 1]
		seeds.resize(seeds.size() - 1)
		if blocked[seed] != 0 or codes[seed] >> MapCell.VARIANT_BITS != target:
			continue
		@warning_ignore("integer_division")
		var row: int = seed / width
		var row_start: int = row * width
		# Grow the run left and right along the row.
		var left: int = seed - row_start
		while left > 0 and blocked[row_start + left - 1] == 0 \
				and codes[row_start + left - 1] >> MapCell.VARIANT_BITS == target:
			left -= 1
		var right: int = seed - row_start
		while right < width - 1 and blocked[row_start + right + 1] == 0 \
				and codes[row_start + right + 1] >> MapCell.VARIANT_BITS == target:
			right += 1
		for col: int in range(left, right + 1):
			blocked[row_start + col] = 1
			result.append(row_start + col)
		for next_row: int in [row - 1, row + 1]:
			if next_row < 0 or next_row >= height:
				continue
			var next_start: int = next_row * width
			var in_run: bool = false
			var touched: Vector2i = _touched_columns(map.grid.offset_type, row, next_row, left, right)
			for col: int in range(maxi(touched.x, 0), mini(touched.y, width - 1) + 1):
				var index: int = next_start + col
				if blocked[index] == 0 and codes[index] >> MapCell.VARIANT_BITS == target:
					if not in_run:
						seeds.append(index)
						in_run = true
				else:
					in_run = false
	return result


## Returns the first and last column of [param next_row] (the row above or below) that touch
## the run of columns [param left] to [param right] in [param row]; every column between does.
static func _touched_columns(
		offset_type: HexCoordinates.OffsetType, row: int, next_row: int, left: int, right: int) -> Vector2i:
	if offset_type == HexCoordinates.OffsetType.EVEN_Q:
		# Every hex touches its own column; in the row above, odd columns also touch both
		# neighbouring columns, and in the row below, even ones do.
		var reaching: int = 1 if next_row < row else 0
		return Vector2i(left - int((left & 1) == reaching), right + int((right & 1) == reaching))
	# Even rows touch columns c and c + 1 in the rows above and below; odd rows c - 1 and c.
	var shift: int = 0 if (row & 1) == 0 else -1
	return Vector2i(left + shift, right + shift + 1)


## Returns a command that fills the region around [param start] (see [method region]) with
## [param terrain_id], giving each hex a random variant in [0, [param variant_count]) from
## [param rng]. Empty if the layer is missing or locked, or the region already has that terrain.
static func fill(
	map: MapData, layer_id: int, start: Vector2i, terrain_id: StringName,
	variant_count: int, rng: RandomNumberGenerator, limit: HexSelection = null
) -> SetCellsCommand:
	var layer: MapLayer = map.get_layer(layer_id)
	if layer == null or layer.locked or terrain_id.is_empty():
		return SetCellsCommand.new(map, layer_id, "Fill")
	var start_cell: MapCell = layer.get_cell(start)
	if start_cell != null and start_cell.terrain_id == terrain_id:
		return SetCellsCommand.new(map, layer_id, "Fill")
	var indices: PackedInt32Array = region(map, layer_id, start, limit)
	var codes: PackedInt32Array = layer.get_codes()
	var base_code: int = MapCell.terrain_index(terrain_id) << MapCell.VARIANT_BITS
	var last_variant: int = clampi(variant_count - 1, 0, MapCell.VARIANT_MASK)
	var before := PackedInt32Array()
	var after := PackedInt32Array()
	before.resize(indices.size())
	after.resize(indices.size())
	for i: int in indices.size():
		before[i] = codes[indices[i]]
		after[i] = base_code | (rng.randi_range(0, last_variant) if last_variant > 0 else 0)
	return SetCellsCommand.from_codes(map, layer_id, "Fill", indices, before, after)
