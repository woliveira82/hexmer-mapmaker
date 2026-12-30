class_name HexGrid
## Bounds of a finite hex map: [member width] columns by [member height] rows in offset
## coordinates of [member offset_type]. Holds no cell content; it only answers which axial
## hexes exist and how they are numbered. The map is rectangular when the offset type fits
## the orientation ([method HexLayout.offset_type_for]); flat-top maps saved before file
## format 5 use EVEN_R and are slanted.

var width: int
var height: int
var offset_type: HexCoordinates.OffsetType


func _init(
		p_width: int, p_height: int,
		p_offset_type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R) -> void:
	assert(p_width > 0 and p_height > 0, "HexGrid dimensions must be positive")
	width = p_width
	height = p_height
	offset_type = p_offset_type


## Returns a copy.
func duplicate() -> HexGrid:
	return HexGrid.new(width, height, offset_type)


## Returns the offset coordinates (col, row) of axial [param hex].
func to_offset(hex: Vector2i) -> Vector2i:
	return HexCoordinates.axial_to_offset(hex, offset_type)


## Returns the axial hex at offset coordinates [param offset] (col, row).
func to_axial(offset: Vector2i) -> Vector2i:
	return HexCoordinates.offset_to_axial(offset, offset_type)


## Returns the map-space bounding box of the whole grid placed with [param layout].
func bounds(layout: HexLayout) -> Rect2:
	return layout.offset_rect_bounds(Rect2i(0, 0, width, height), offset_type)


## Returns true if axial [param hex] lies inside the map bounds.
func contains(hex: Vector2i) -> bool:
	var offset: Vector2i = to_offset(hex)
	return offset.x >= 0 and offset.x < width and offset.y >= 0 and offset.y < height


## Returns the grid index of [param hex] ([code]row * width + col[/code] in offset coordinates),
## or -1 if it is outside the map. Layers store their cells by this index.
func index_of(hex: Vector2i) -> int:
	var offset: Vector2i = to_offset(hex)
	if offset.x < 0 or offset.x >= width or offset.y < 0 or offset.y >= height:
		return -1
	return offset.y * width + offset.x


## Returns the axial hex at grid [param index] (see [method index_of]).
@warning_ignore("integer_division")
func hex_at(index: int) -> Vector2i:
	return to_axial(Vector2i(index % width, index / width))


## Returns the number of hexes in the map.
func cell_count() -> int:
	return width * height


## Returns every axial hex in the map, row by row.
func cells() -> Array[Vector2i]:
	return cells_in_offset_rect(Rect2i(0, 0, width, height))


## Returns the axial hexes whose offset (col, row) lies in [param rect],
## clipped to the map bounds, row by row. Used to split the map into chunks.
func cells_in_offset_rect(rect: Rect2i) -> Array[Vector2i]:
	var clipped: Rect2i = rect.intersection(Rect2i(0, 0, width, height))
	var result: Array[Vector2i] = []
	result.resize(clipped.get_area())
	var i: int = 0
	for row: int in range(clipped.position.y, clipped.end.y):
		for col: int in range(clipped.position.x, clipped.end.x):
			result[i] = to_axial(Vector2i(col, row))
			i += 1
	return result
