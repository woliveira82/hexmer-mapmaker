class_name AnnotationPainter
extends RefCounted
## Paints annotations (markers and outlined labels) into an [Image] on the CPU, for PNG
## export. Matches the on-screen [AnnotationRenderer]: same geometry ([MapAnnotation]),
## same font ([method ThemeDB.get_fallback_font]) and outline. Text is shaped with
## [TextLine] and each glyph is copied from the font's glyph cache, so it works headless.
## [method prepare] (main thread: fonts) collects what to draw; [method blend] draws it and
## may run on any thread. Glyph and marker stamps are cached per painter.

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
## Glyph coverage by glyph key; null for glyphs with no pixels.
var _glyph_coverage: Dictionary[String, Image] = {}
## Finished stamps by [member Mark.key]. Only used by [method blend].
var _stamps: Dictionary[String, Image] = {}
var _marks: Array[Mark] = []


## One stamp to blend: a glyph (has [member coverage]) or a marker.
class Mark:
	extends RefCounted
	## Marks with the same key share a stamp.
	var key: String
	var color: Color
	## Glyphs: top-left pixel. Markers: centre.
	var position: Vector2
	var coverage: Image
	var marker: MapAnnotation.Marker = MapAnnotation.Marker.NONE
	var radius: float = 0.0


## Collects the annotations of [param map]'s visible layers (bottom layer first). A hex
## centre at map position p lands at pixel [code]origin + p * scale[/code]. Main thread only.
func prepare(map: MapData, scale: float, origin: Vector2) -> void:
	for layer: MapLayer in map.get_layers():
		if not layer.visible or layer.annotation_count() == 0:
			continue
		var annotations: Dictionary[Vector2i, MapAnnotation] = layer.get_annotations()
		for hex: Vector2i in annotations:
			var annotation: MapAnnotation = annotations[hex]
			var center: Vector2 = origin + map.layout.hex_to_pixel(hex) * scale
			add_marker(annotation, map.layout, scale, center)
			add_text(annotation, map.layout, scale, center)


## Draws everything collected so far into [param image], in order. [param image] is the part
## of the output starting [param top] pixels down. [param is_cancelled] (() -> bool) is asked
## before each mark. Returns false if it was cancelled.
func blend(image: Image, is_cancelled: Callable, top: int = 0) -> bool:
	for mark: Mark in _marks:
		if is_cancelled.call():
			return false
		var stamp: Image = _stamps.get(mark.key)
		if stamp == null:
			stamp = _tinted(mark.coverage, mark.color) if mark.coverage != null \
				else _make_marker_stamp(mark.marker, mark.radius, mark.color)
			_stamps[mark.key] = stamp
		var top_left: Vector2 = mark.position
		if mark.coverage == null:
			top_left -= Vector2(stamp.get_size()) / 2.0
		image.blend_rect(stamp, Rect2i(Vector2i.ZERO, stamp.get_size()), Vector2i(top_left.round()) - Vector2i(0, top))
	return true


## Collects [param annotation]'s marker centred on pixel [param center].
func add_marker(annotation: MapAnnotation, layout: HexLayout, scale: float, center: Vector2) -> void:
	if annotation.marker == MapAnnotation.Marker.NONE:
		return
	var radius: float = annotation.marker_radius(layout) * scale
	if radius < MIN_MARKER_PX:
		return
	var mark := Mark.new()
	mark.key = "marker:%d:%.2f:%s" % [annotation.marker, radius, annotation.color.to_html(true)]
	mark.color = annotation.color
	mark.position = center
	mark.marker = annotation.marker
	mark.radius = radius
	_marks.append(mark)


## Collects [param annotation]'s label (outline first, then the text) centred on its text
## position relative to pixel [param center]. Returns the font size used (0 if skipped).
func add_text(annotation: MapAnnotation, layout: HexLayout, scale: float, center: Vector2) -> int:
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
	_add_glyphs(glyphs, baseline, outline_px, MapAnnotation.OUTLINE_COLOR)
	_add_glyphs(glyphs, baseline, 0, annotation.color)
	return font_px


## Collects each shaped glyph at its pen position; [param outline_px] > 0 uses the outline
## glyphs instead of the fill.
func _add_glyphs(glyphs: Array[Dictionary], baseline: Vector2, outline_px: int, color: Color) -> void:
	var pen: Vector2 = baseline
	for glyph: Dictionary in glyphs:
		var font_rid: RID = glyph["font_rid"]
		var index: int = glyph["index"]
		var glyph_key: String = "%d:%d:%d:%d" % [font_rid.get_id(), glyph["font_size"], outline_px, index]
		if not _glyph_coverage.has(glyph_key):
			_glyph_coverage[glyph_key] = _coverage(font_rid, glyph["font_size"], outline_px, index)
		if _glyph_coverage[glyph_key] != null:
			var size_key := Vector2i(glyph["font_size"], outline_px)
			var mark := Mark.new()
			mark.key = "%s:%s" % [glyph_key, color.to_html(true)]
			mark.color = color
			mark.position = pen + (glyph["offset"] as Vector2) + _text_server.font_get_glyph_offset(font_rid, size_key, index)
			mark.coverage = _glyph_coverage[glyph_key]
			_marks.append(mark)
		pen.x += glyph["advance"]


## Returns the glyph's coverage from the font's cache, or null for glyphs with no pixels
## (spaces, missing glyphs).
func _coverage(font_rid: RID, font_size: int, outline_px: int, index: int) -> Image:
	if not font_rid.is_valid() or index == 0:
		return null
	var key := Vector2i(font_size, outline_px)
	_text_server.font_render_glyph(font_rid, key, index)
	var texture_index: int = _text_server.font_get_glyph_texture_idx(font_rid, key, index)
	var uv := Rect2i(_text_server.font_get_glyph_uv_rect(font_rid, key, index))
	if texture_index < 0 or uv.size.x <= 0 or uv.size.y <= 0:
		return null
	var coverage: Image = _text_server.font_get_texture_image(font_rid, key, texture_index).get_region(uv)
	coverage.convert(Image.FORMAT_RGBA8)
	return coverage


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
