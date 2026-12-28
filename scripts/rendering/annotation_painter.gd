class_name AnnotationPainter
extends RefCounted
## Paints annotations (markers and outlined labels) into an [Image] on the CPU, for PNG
## export. Matches the on-screen [AnnotationRenderer]: same geometry ([MapAnnotation]),
## same font ([method ThemeDB.get_fallback_font]) and outline. Text is shaped with
## [TextLine] and each glyph is copied from the font's glyph cache, so it works headless.
## Glyph and marker stamps are cached per painter.

## Labels smaller than this (font pixels) are skipped.
const MIN_TEXT_PX: int = 4
## Largest font size used; bigger labels are drawn at this size.
const MAX_TEXT_PX: int = 1024
## Markers smaller than this radius (pixels) are skipped.
const MIN_MARKER_PX: float = 1.0
## Marker outline width relative to the marker radius (at least 1 px).
const MARKER_OUTLINE_FACTOR: float = 0.12
## Sub-samples per pixel side when filling marker polygons (anti-aliasing).
const MARKER_SUBSAMPLES: int = 3

var _font: Font = ThemeDB.fallback_font
var _text_server: TextServer = TextServerManager.get_primary_interface()
var _glyph_stamps: Dictionary[String, Image] = {}
var _marker_stamps: Dictionary[String, Image] = {}


## Paints the annotations of [param map]'s visible layers (bottom layer first) into
## [param image]. A hex centre at map position p lands at pixel [code]origin + p * scale[/code].
func paint(image: Image, map: MapData, scale: float, origin: Vector2) -> void:
	for layer: MapLayer in map.get_layers():
		if not layer.visible or layer.annotation_count() == 0:
			continue
		var annotations: Dictionary[Vector2i, MapAnnotation] = layer.get_annotations()
		for hex: Vector2i in annotations:
			var annotation: MapAnnotation = annotations[hex]
			var center: Vector2 = origin + map.layout.hex_to_pixel(hex) * scale
			paint_marker(image, annotation, map.layout, scale, center)
			paint_text(image, annotation, map.layout, scale, center)


## Paints [param annotation]'s marker centred on pixel [param center].
func paint_marker(image: Image, annotation: MapAnnotation, layout: HexLayout, scale: float, center: Vector2) -> void:
	if annotation.marker == MapAnnotation.Marker.NONE:
		return
	var radius: float = annotation.marker_radius(layout) * scale
	if radius < MIN_MARKER_PX:
		return
	var key: String = "%d:%.2f:%s" % [annotation.marker, radius, annotation.color.to_html(true)]
	var stamp: Image = _marker_stamps.get(key)
	if stamp == null:
		stamp = _make_marker_stamp(annotation.marker, radius, annotation.color)
		_marker_stamps[key] = stamp
	var top_left: Vector2 = center - Vector2(stamp.get_size()) / 2.0
	image.blend_rect(stamp, Rect2i(Vector2i.ZERO, stamp.get_size()), Vector2i(top_left.round()))


## Paints [param annotation]'s label (outline first, then the text) centred on its text
## position relative to pixel [param center]. Returns the font size used (0 if skipped).
func paint_text(image: Image, annotation: MapAnnotation, layout: HexLayout, scale: float, center: Vector2) -> int:
	if annotation.text.is_empty() or _font == null:
		return 0
	var font_px: int = mini(roundi(annotation.text_height(layout) * scale), MAX_TEXT_PX)
	if font_px < MIN_TEXT_PX:
		return 0
	var line := TextLine.new()
	line.add_string(annotation.text, _font, font_px)
	var glyphs: Array[Dictionary] = _text_server.shaped_text_get_glyphs(line.get_rid())
	var width: float = 0.0
	for glyph: Dictionary in glyphs:
		width += glyph["advance"]
	var text_center: Vector2 = center + annotation.text_center_offset(layout) * scale
	var baseline := Vector2(
		text_center.x - width / 2.0,
		text_center.y + (_font.get_ascent(font_px) - _font.get_descent(font_px)) / 2.0)
	var outline_px: int = maxi(1, roundi(font_px * MapAnnotation.TEXT_OUTLINE_FACTOR))
	_paint_glyphs(image, glyphs, baseline, outline_px, MapAnnotation.OUTLINE_COLOR)
	_paint_glyphs(image, glyphs, baseline, 0, annotation.color)
	return font_px


## Blends each shaped glyph at its pen position; [param outline_px] > 0 draws the outline
## glyphs instead of the fill.
func _paint_glyphs(image: Image, glyphs: Array[Dictionary], baseline: Vector2, outline_px: int, color: Color) -> void:
	var pen: Vector2 = baseline
	for glyph: Dictionary in glyphs:
		var stamp: Image = _glyph_stamp(glyph["font_rid"], glyph["font_size"], outline_px, glyph["index"], color)
		if stamp != null:
			var key := Vector2i(glyph["font_size"], outline_px)
			var offset: Vector2 = _text_server.font_get_glyph_offset(glyph["font_rid"], key, glyph["index"])
			var top_left: Vector2 = pen + (glyph["offset"] as Vector2) + offset
			image.blend_rect(stamp, Rect2i(Vector2i.ZERO, stamp.get_size()), Vector2i(top_left.round()))
		pen.x += glyph["advance"]


## Returns the glyph's coverage from the font's cache, tinted with [param color], or null
## for glyphs with no pixels (spaces, missing glyphs).
func _glyph_stamp(font_rid: RID, font_size: int, outline_px: int, index: int, color: Color) -> Image:
	if not font_rid.is_valid() or index == 0:
		return null
	var key_text: String = "%d:%d:%d:%d:%s" % [font_rid.get_id(), font_size, outline_px, index, color.to_html(true)]
	if _glyph_stamps.has(key_text):
		return _glyph_stamps[key_text]
	var key := Vector2i(font_size, outline_px)
	_text_server.font_render_glyph(font_rid, key, index)
	var texture_index: int = _text_server.font_get_glyph_texture_idx(font_rid, key, index)
	var uv := Rect2i(_text_server.font_get_glyph_uv_rect(font_rid, key, index))
	var stamp: Image = null
	if texture_index >= 0 and uv.size.x > 0 and uv.size.y > 0:
		var coverage: Image = _text_server.font_get_texture_image(font_rid, key, texture_index).get_region(uv)
		coverage.convert(Image.FORMAT_RGBA8)
		stamp = _tinted(coverage, color)
	_glyph_stamps[key_text] = stamp
	return stamp


## Returns an image of [param color] whose alpha is [param coverage]'s alpha times the
## colour's (RGBA8 data: alpha is every 4th byte).
static func _tinted(coverage: Image, color: Color) -> Image:
	var data: PackedByteArray = coverage.get_data()
	var r: int = color.r8
	var g: int = color.g8
	var b: int = color.b8
	for i: int in range(0, data.size(), 4):
		data[i] = r
		data[i + 1] = g
		data[i + 2] = b
		data[i + 3] = roundi(data[i + 3] * color.a)
	return Image.create_from_data(coverage.get_width(), coverage.get_height(), false, Image.FORMAT_RGBA8, data)


## Rasterises a marker: its outline grown by the outline width in
## [constant MapAnnotation.OUTLINE_COLOR], then the shape in [param color], anti-aliased.
static func _make_marker_stamp(marker: MapAnnotation.Marker, radius: float, color: Color) -> Image:
	var outline: float = maxf(1.0, radius * MARKER_OUTLINE_FACTOR)
	var side: int = ceili((radius + outline) * 2.0) + 2
	var center := Vector2(side, side) / 2.0
	var fill := MapAnnotation.marker_shape(marker, radius)
	for i: int in fill.size():
		fill[i] += center
	var grown: Array[PackedVector2Array] = Geometry2D.offset_polygon(fill, outline, Geometry2D.JOIN_MITER)
	var rim: PackedVector2Array = grown[0] if not grown.is_empty() else fill
	var stamp := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	var samples: int = MARKER_SUBSAMPLES * MARKER_SUBSAMPLES
	for y: int in side:
		for x: int in side:
			var in_rim: int = 0
			var in_fill: int = 0
			for sy: int in MARKER_SUBSAMPLES:
				for sx: int in MARKER_SUBSAMPLES:
					var p := Vector2(x + (sx + 0.5) / MARKER_SUBSAMPLES, y + (sy + 0.5) / MARKER_SUBSAMPLES)
					if Geometry2D.is_point_in_polygon(p, rim):
						in_rim += 1
						if Geometry2D.is_point_in_polygon(p, fill):
							in_fill += 1
			if in_rim == 0:
				continue
			var outline_color: Color = MapAnnotation.OUTLINE_COLOR
			var pixel := Color(outline_color, outline_color.a * float(in_rim) / samples)
			pixel = pixel.blend(Color(color, color.a * float(in_fill) / samples))
			stamp.set_pixel(x, y, pixel)
	return stamp
