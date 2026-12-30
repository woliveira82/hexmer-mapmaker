class_name HexSelection
## The selected hexes of a [code]width × height[/code] map ([HexGrid]), with set operations and
## outline geometry. Stored as one byte per hex indexed like [method HexGrid.index_of], plus
## per-row counts, so large rectangles are cheap to select, outline and query. Pure data:
## no nodes; hexes outside the bounds are ignored.

## How new hexes combine with the current selection.
enum Mode { REPLACE, ADD, SUBTRACT }

const HEX_EDGES: int = 6

var width: int
var height: int
var offset_type: HexCoordinates.OffsetType

var _mask := PackedByteArray()
var _row_counts := PackedInt32Array()
var _count: int = 0


func _init(
		p_width: int, p_height: int,
		p_offset_type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R) -> void:
	width = p_width
	height = p_height
	offset_type = p_offset_type
	_mask.resize(width * height)
	_row_counts.resize(height)


## Returns the rectangle in offset coordinates of [param type] (inclusive of both corners)
## spanned by axial hexes [param a] and [param b], in either order. Not clipped to any map.
static func offset_rect_between(
		a: Vector2i, b: Vector2i,
		type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R) -> Rect2i:
	var oa: Vector2i = HexCoordinates.axial_to_offset(a, type)
	var ob: Vector2i = HexCoordinates.axial_to_offset(b, type)
	var top_left := Vector2i(mini(oa.x, ob.x), mini(oa.y, ob.y))
	var bottom_right := Vector2i(maxi(oa.x, ob.x), maxi(oa.y, ob.y))
	return Rect2i(top_left, bottom_right - top_left + Vector2i.ONE)


## Returns the outline of the hexes whose offset of [param type] lies in [param rect] as segment
## pairs (for draw_multiline). Only the rectangle's border hexes are visited, so this stays
## cheap for large rectangles. Used for drag previews.
static func offset_rect_outline(
		rect: Rect2i, layout: HexLayout,
		type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R) -> PackedVector2Array:
	var segments := PackedVector2Array()
	if not rect.has_area():
		return segments
	var geometry := _EdgeGeometry.new(layout)
	for row: int in range(rect.position.y, rect.end.y):
		var whole_row: bool = row == rect.position.y or row == rect.end.y - 1
		var step: int = 1 if whole_row else maxi(rect.size.x - 1, 1)
		for col: int in range(rect.position.x, rect.end.x, step):
			var hex: Vector2i = HexCoordinates.offset_to_axial(Vector2i(col, row), type)
			for i: int in HEX_EDGES:
				if not rect.has_point(HexCoordinates.axial_to_offset(hex + geometry.neighbours[i], type)):
					geometry.append_edge(segments, hex, i)
	return segments


## Returns the axial offset to the neighbour across each edge i (corner i to corner i + 1)
## of [param layout], so outlines work in either orientation.
static func edge_neighbour_offsets(layout: HexLayout) -> Array[Vector2i]:
	var center: Vector2 = layout.hex_to_pixel(Vector2i.ZERO)
	var result: Array[Vector2i] = []
	for i: int in HEX_EDGES:
		# The neighbour's centre is twice the edge midpoint away.
		var across: Vector2 = layout.corner_offset(i) + layout.corner_offset((i + 1) % HEX_EDGES)
		result.append(layout.pixel_to_hex(center + across))
	return result


## Returns true if [param hex] is selected.
func has(hex: Vector2i) -> bool:
	var index: int = _index_of(hex)
	return index >= 0 and _mask[index] != 0


## Returns the number of selected hexes.
func size() -> int:
	return _count


## Returns true if nothing is selected.
func is_empty() -> bool:
	return _count == 0


## Returns every selected hex, row by row.
func hexes() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for row: int in height:
		if _row_counts[row] == 0:
			continue
		for col: int in width:
			if _mask[row * width + col] != 0:
				result.append(HexCoordinates.offset_to_axial(Vector2i(col, row), offset_type))
	return result


## Returns the first selected hex in row order, or Vector2i.ZERO if empty.
func first() -> Vector2i:
	for row: int in height:
		if _row_counts[row] == 0:
			continue
		for col: int in width:
			if _mask[row * width + col] != 0:
				return HexCoordinates.offset_to_axial(Vector2i(col, row), offset_type)
	return Vector2i.ZERO


## Returns a copy of the selection mask: 1 per selected hex, indexed like
## [method HexGrid.index_of].
func get_mask() -> PackedByteArray:
	return _mask.duplicate()


## Deselects everything. Returns true if anything was selected.
func clear() -> bool:
	if _count == 0:
		return false
	_mask.fill(0)
	_row_counts.fill(0)
	_count = 0
	return true


## Combines [param new_hexes] with the selection according to [param mode]. Hexes outside
## the bounds are ignored. Returns true if the selection changed.
func apply(new_hexes: Array[Vector2i], mode: Mode) -> bool:
	# Packed arrays are shared by reference in GDScript, so snapshot with duplicate().
	var before: PackedByteArray = _mask.duplicate()
	if mode == Mode.REPLACE:
		clear()
	var value: int = 0 if mode == Mode.SUBTRACT else 1
	for hex: Vector2i in new_hexes:
		var index: int = _index_of(hex)
		if index >= 0:
			_set_index(index, value)
	return _mask != before


## Combines the hexes whose offset lies in [param rect] (clipped to the bounds) with
## the selection according to [param mode]. Returns true if the selection changed.
func apply_offset_rect(rect: Rect2i, mode: Mode) -> bool:
	var before: PackedByteArray = _mask.duplicate()
	if mode == Mode.REPLACE:
		clear()
	var clipped: Rect2i = rect.intersection(Rect2i(0, 0, width, height))
	var value: int = 0 if mode == Mode.SUBTRACT else 1
	for row: int in range(clipped.position.y, clipped.end.y):
		var row_start: int = row * width
		var changed: int = 0
		for col: int in range(clipped.position.x, clipped.end.x):
			if _mask[row_start + col] != value:
				_mask[row_start + col] = value
				changed += 1
		var delta: int = changed if value == 1 else -changed
		_row_counts[row] += delta
		_count += delta
	return _mask != before


## Returns the selection's outline as segment pairs (for draw_multiline): every hex edge
## whose neighbour across it is not selected. Holes and separate groups get their own
## outlines. Rows fully selected along with both neighbouring rows only check their two end
## hexes, so large rectangular selections are cheap.
func outline(layout: HexLayout) -> PackedVector2Array:
	var segments := PackedVector2Array()
	var geometry := _EdgeGeometry.new(layout)
	for row: int in height:
		if _row_counts[row] == 0:
			continue
		var interior: bool = row > 0 and row < height - 1 and _row_counts[row] == width \
				and _row_counts[row - 1] == width and _row_counts[row + 1] == width
		var step: int = maxi(width - 1, 1) if interior else 1
		for col: int in range(0, width, step):
			if _mask[row * width + col] == 0:
				continue
			var hex: Vector2i = HexCoordinates.offset_to_axial(Vector2i(col, row), offset_type)
			for i: int in HEX_EDGES:
				if not has(hex + geometry.neighbours[i]):
					geometry.append_edge(segments, hex, i)
	return segments


func _set_index(index: int, value: int) -> void:
	if _mask[index] == value:
		return
	_mask[index] = value
	var delta: int = 1 if value == 1 else -1
	@warning_ignore("integer_division")
	var row: int = index / width
	_row_counts[row] += delta
	_count += delta


func _index_of(hex: Vector2i) -> int:
	var offset: Vector2i = HexCoordinates.axial_to_offset(hex, offset_type)
	if offset.x < 0 or offset.x >= width or offset.y < 0 or offset.y >= height:
		return -1
	return offset.y * width + offset.x


## Per-layout edge data shared by the outline builders.
class _EdgeGeometry:
	var neighbours: Array[Vector2i]
	var corners := PackedVector2Array()
	var layout: HexLayout

	func _init(p_layout: HexLayout) -> void:
		layout = p_layout
		neighbours = HexSelection.edge_neighbour_offsets(p_layout)
		for i: int in HEX_EDGES:
			corners.append(p_layout.corner_offset(i))

	## Appends edge [param i] of [param hex] (corner i to corner i + 1) to [param segments].
	func append_edge(segments: PackedVector2Array, hex: Vector2i, i: int) -> void:
		var center: Vector2 = layout.hex_to_pixel(hex)
		segments.append(center + corners[i])
		segments.append(center + corners[(i + 1) % HEX_EDGES])
