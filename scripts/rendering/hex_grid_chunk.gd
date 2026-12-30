class_name HexGridChunk
extends Node2D
## One batch of hex outlines, drawn with a single draw_multiline call. Segments are built
## on the first draw, so chunks that are never shown (see [method HexMapRenderer.set_view])
## cost almost nothing.

## Six edges, two points each.
const SEGMENT_POINTS_PER_HEX: int = 12

## Map-space bounding box of everything this chunk draws.
var bounds: Rect2

var _grid: HexGrid
var _offset_rect: Rect2i
var _layout: HexLayout
var _segments := PackedVector2Array()
var _color: Color
var _width: float


## Sets the hexes to outline: those of [param grid] whose offset lies in
## [param offset_rect] (clipped to the grid), placed with [param layout]. Geometry is built
## lazily when drawn.
func setup(grid: HexGrid, offset_rect: Rect2i, layout: HexLayout, color: Color, width: float) -> void:
	_grid = grid
	_offset_rect = offset_rect.intersection(Rect2i(0, 0, grid.width, grid.height))
	_layout = layout
	_color = color
	_width = width
	_segments.clear()
	bounds = layout.offset_rect_bounds(_offset_rect, grid.offset_type)
	queue_redraw()


## Returns the number of hexes outlined by this chunk.
func hex_count() -> int:
	return _offset_rect.get_area()


## Returns true once the outline geometry has been built.
func is_built() -> bool:
	return not _segments.is_empty() or not _offset_rect.has_area()


func _draw() -> void:
	if _segments.is_empty():
		_build_segments()
	if not _segments.is_empty():
		draw_multiline(_segments, _color, _width)


func _build_segments() -> void:
	var offsets := PackedVector2Array()
	for i: int in range(6):
		offsets.append(_layout.corner_offset(i))
	var hexes: Array[Vector2i] = _grid.cells_in_offset_rect(_offset_rect)
	_segments.resize(hexes.size() * SEGMENT_POINTS_PER_HEX)
	var index: int = 0
	for hex: Vector2i in hexes:
		var center: Vector2 = _layout.hex_to_pixel(hex)
		for i: int in range(6):
			_segments[index] = center + offsets[i]
			_segments[index + 1] = center + offsets[(i + 1) % 6]
			index += 2
