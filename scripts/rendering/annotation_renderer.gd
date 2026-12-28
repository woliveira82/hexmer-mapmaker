class_name AnnotationRenderer
extends Node2D
## Draws the annotations of every visible layer (bottom layer first) above the map: markers
## as filled, outlined polygons and labels as outlined text. One node draws the whole map
## and skips annotations outside the view. Text is laid out at screen resolution for the
## current zoom, so labels stay sharp; labels too small to read are skipped.

## Labels smaller than this on screen (font pixels) are not drawn.
@export var min_text_px: int = 5
## Largest font size used on screen; bigger labels are drawn at this size.
@export var max_text_px: int = 512
## Markers smaller than this radius on screen are not drawn.
@export var min_marker_px: float = 1.5
## Colour of the outline around text and markers.
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.85)
## Marker outline width in screen pixels.
@export var marker_outline_px: float = 1.5

## Text outline width relative to the font size.
const TEXT_OUTLINE_FACTOR: float = 0.18
## Rough average glyph width relative to the font size, for culling.
const GLYPH_WIDTH_FACTOR: float = 0.7

var _map: MapData
var _view_rect: Rect2
var _has_view: bool = false
var _zoom: float = 1.0
var _font: Font


## One annotation to draw: where and what.
class Item:
	extends RefCounted
	var layer_id: int
	var hex: Vector2i
	var center: Vector2
	var annotation: MapAnnotation


func _ready() -> void:
	_font = ThemeDB.fallback_font


## Draws the annotations of [param map] and redraws whenever they or its layers change.
func set_map(map: MapData) -> void:
	if _map != null:
		_map.annotations_changed.disconnect(_on_annotations_changed)
		_map.layers_changed.disconnect(queue_redraw)
	_map = map
	_map.annotations_changed.connect(_on_annotations_changed)
	_map.layers_changed.connect(queue_redraw)
	queue_redraw()


## Sets the visible map-space rectangle and the camera zoom (screen pixels per map unit).
func set_view(view_rect: Rect2, zoom_level: float) -> void:
	_view_rect = view_rect
	_has_view = true
	_zoom = maxf(zoom_level, 0.0001)
	queue_redraw()


## Returns the annotations that would be drawn now, bottom layer first: those on visible
## layers near the view (all of them before a view is set).
func get_items() -> Array[Item]:
	var items: Array[Item] = []
	if _map == null:
		return items
	var layout: HexLayout = _map.layout
	for layer: MapLayer in _map.get_layers():
		if not layer.visible or layer.annotation_count() == 0:
			continue
		var annotations: Dictionary[Vector2i, MapAnnotation] = layer.get_annotations()
		for hex: Vector2i in annotations:
			var item := Item.new()
			item.layer_id = layer.id
			item.hex = hex
			item.center = layout.hex_to_pixel(hex)
			item.annotation = annotations[hex]
			if not _has_view or _view_rect.intersects(_bounds(item, layout)):
				items.append(item)
	return items


func _draw() -> void:
	if _map == null:
		return
	var layout: HexLayout = _map.layout
	for item: Item in get_items():
		_draw_marker(item, layout)
		_draw_text(item, layout)
	draw_set_transform(Vector2.ZERO)


func _draw_marker(item: Item, layout: HexLayout) -> void:
	var annotation: MapAnnotation = item.annotation
	if annotation.marker == MapAnnotation.Marker.NONE \
			or annotation.marker_radius(layout) * _zoom < min_marker_px:
		return
	var points: PackedVector2Array = annotation.marker_polygon(layout)
	for i: int in points.size():
		points[i] += item.center
	draw_colored_polygon(points, annotation.color)
	points.append(points[0])
	draw_polyline(points, outline_color, marker_outline_px / _zoom, true)


func _draw_text(item: Item, layout: HexLayout) -> void:
	var annotation: MapAnnotation = item.annotation
	if annotation.text.is_empty() or _font == null:
		return
	var font_px: int = mini(roundi(annotation.text_height(layout) * _zoom), max_text_px)
	if font_px < min_text_px:
		return
	# Draw in screen pixels around the text's centre, so glyphs are rasterised at the size shown.
	draw_set_transform(item.center + annotation.text_center_offset(layout), 0.0, Vector2.ONE / _zoom)
	var width: float = _font.get_string_size(annotation.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x
	var baseline := Vector2(-width / 2.0, (_font.get_ascent(font_px) - _font.get_descent(font_px)) / 2.0)
	var outline_px: int = maxi(1, roundi(font_px * TEXT_OUTLINE_FACTOR))
	draw_string_outline(_font, baseline, annotation.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, outline_px, outline_color)
	draw_string(_font, baseline, annotation.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, annotation.color)
	draw_set_transform(Vector2.ZERO)


## Returns a generous map-space box around everything [param item] draws.
func _bounds(item: Item, layout: HexLayout) -> Rect2:
	var annotation: MapAnnotation = item.annotation
	var height: float = annotation.text_height(layout)
	var radius: float = annotation.marker_radius(layout)
	var half := Vector2(
		maxf(radius, height * GLYPH_WIDTH_FACTOR * annotation.text.length() / 2.0),
		radius + height * 2.0)
	return Rect2(item.center - half, half * 2.0)


func _on_annotations_changed(_layer_id: int, _hex: Vector2i) -> void:
	queue_redraw()
