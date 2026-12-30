class_name HexHighlight
extends Node2D
## Draws the hover outline, the selection's outline and the rectangle being dragged, on top
## of the grid. Outlines are precomputed segment arrays drawn with one draw_multiline each.
## Line width is given in screen pixels and stays constant across zoom levels.

@export var hover_color: Color = Color(1.0, 1.0, 1.0, 0.7)
@export var selected_color: Color = Color(1.0, 0.75, 0.2)
## Outline of a drag rectangle that will be removed from the selection.
@export var subtract_color: Color = Color(1.0, 0.35, 0.3)
## Outline width in screen pixels.
@export var line_width_px: float = 2.0

## Layout used to place the outlines. Set before showing anything.
var layout: HexLayout
## The map's offset type, for drag rectangles. Set along with [member layout].
var offset_type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R

var _hover_hex: Vector2i
var _show_hover: bool = false
var _selection_segments := PackedVector2Array()
var _preview_segments := PackedVector2Array()
var _preview_color: Color
var _zoom: float = 1.0


## Shows or hides the hover outline on [param hex].
func set_hover(hex: Vector2i, visible_on_map: bool) -> void:
	_hover_hex = hex
	_show_hover = visible_on_map
	queue_redraw()


## Outlines [param selection] (recomputed now, not every frame).
func set_selection(selection: HexSelection) -> void:
	_selection_segments = selection.outline(layout) if layout != null else PackedVector2Array()
	queue_redraw()


## Outlines the offset [param rect] being dragged, or hides it when [param active]
## is false. Subtracting drags use [member subtract_color].
func set_preview(rect: Rect2i, mode: HexSelection.Mode, active: bool) -> void:
	_preview_segments = HexSelection.offset_rect_outline(rect, layout, offset_type) if active and layout != null else PackedVector2Array()
	_preview_color = subtract_color if mode == HexSelection.Mode.SUBTRACT else selected_color
	queue_redraw()


## Returns the number of outline segments drawn for the selection and the drag preview.
func get_segment_counts() -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(_selection_segments.size() / 2, _preview_segments.size() / 2)


## Tells the highlight the camera zoom so line width stays constant on screen.
func set_zoom(zoom_level: float) -> void:
	_zoom = maxf(zoom_level, 0.0001)
	queue_redraw()


func _draw() -> void:
	if layout == null:
		return
	var width: float = line_width_px / _zoom
	if _show_hover:
		_draw_outline(_hover_hex, hover_color, width)
	if not _selection_segments.is_empty():
		draw_multiline(_selection_segments, selected_color, width)
	if not _preview_segments.is_empty():
		draw_multiline(_preview_segments, _preview_color, width)


func _draw_outline(hex: Vector2i, color: Color, width: float) -> void:
	var points: PackedVector2Array = layout.polygon_corners(hex)
	points.append(points[0])
	draw_polyline(points, color, width, true)
