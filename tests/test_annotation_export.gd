extends GutTest
## Annotations in PNG export: AnnotationPainter markers and text (headless, CPU), layer
## visibility, the export option, and determinism.

const ORANGE: Color = Color(1.0, 0.5, 0.0)

var _registry := TerrainRegistry.new()


func _map(orientation := HexLayout.HexOrientation.POINTY_TOP) -> MapData:
	var map := MapData.new(HexGrid.new(5, 4), HexLayout.new(orientation, Vector2(32, 32)))
	map.add_layer("Base")
	map.add_layer("Annotations")
	return map


func _settings(scale: float = 1.0) -> MapImageRenderer.Settings:
	var settings := MapImageRenderer.Settings.new()
	settings.scale = scale
	settings.background = Color.TRANSPARENT
	return settings


func _top_id(map: MapData) -> int:
	return map.get_layers()[1].id


## Returns the pixel position of [param hex]'s centre in an export with [param settings].
func _center(map: MapData, hex: Vector2i, settings: MapImageRenderer.Settings) -> Vector2:
	var origin: Vector2 = Vector2.ONE * settings.margin - MapImageRenderer.map_bounds(map).position * settings.scale
	return origin + map.layout.hex_to_pixel(hex) * settings.scale


## Returns the bounding box of pixels with alpha above 0.5 inside [param area] (empty if none).
func _opaque_bounds(image: Image, area: Rect2i = Rect2i()) -> Rect2i:
	if area.size == Vector2i.ZERO:
		area = Rect2i(Vector2i.ZERO, image.get_size())
	area = area.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var bounds := Rect2i()
	var found: bool = false
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if image.get_pixel(x, y).a > 0.5:
				bounds = Rect2i(x, y, 1, 1) if not found else bounds.expand(Vector2i(x, y)).expand(Vector2i(x + 1, y + 1))
				found = true
	return bounds


func _has_color(image: Image, color: Color, tolerance: float = 0.1) -> bool:
	for y: int in image.get_height():
		for x: int in image.get_width():
			var pixel: Color = image.get_pixel(x, y)
			if pixel.a > 0.9 and absf(pixel.r - color.r) < tolerance and absf(pixel.g - color.g) < tolerance \
					and absf(pixel.b - color.b) < tolerance:
				return true
	return false


func test_marker_is_filled_and_outlined_at_the_hex_centre() -> void:
	for orientation: HexLayout.HexOrientation in [HexLayout.HexOrientation.POINTY_TOP, HexLayout.HexOrientation.FLAT_TOP]:
		var map := _map(orientation)
		var hex := Vector2i(1, 1)
		map.set_annotation(_top_id(map), hex, MapAnnotation.new("", MapAnnotation.Marker.SQUARE, ORANGE, 2.0))
		var settings := _settings()
		var image: Image = MapImageRenderer.new().render(map, _registry, settings)
		var center: Vector2 = _center(map, hex, settings)
		var pixel: Color = image.get_pixelv(Vector2i(center))
		assert_almost_eq(pixel.r, ORANGE.r, 0.02)
		assert_almost_eq(pixel.g, ORANGE.g, 0.02)
		var radius: float = map.get_annotation(_top_id(map), hex).marker_radius(map.layout)
		var bounds: Rect2i = _opaque_bounds(image)
		assert_almost_eq(bounds.get_center().x, roundi(center.x), 2, "centred horizontally")
		assert_almost_eq(bounds.get_center().y, roundi(center.y), 2, "centred vertically")
		assert_gt(bounds.size.x, radius * 0.7 * 2.0, "square side plus outline")
		var edge: Color = image.get_pixel(bounds.position.x, roundi(center.y))
		assert_lt(edge.r, 0.3, "dark outline at the edge")


func test_label_text_is_drawn_centred_with_its_colour_and_outline() -> void:
	var map := _map()
	var hex := Vector2i(1, 2)
	map.set_annotation(_top_id(map), hex, MapAnnotation.new("HEXMER", MapAnnotation.Marker.NONE, ORANGE, 2.0))
	var settings := _settings(2.0)
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	var center: Vector2 = _center(map, hex, settings)
	var bounds: Rect2i = _opaque_bounds(image)
	assert_ne(bounds.size, Vector2i.ZERO, "text drawn")
	assert_almost_eq(float(bounds.get_center().x), center.x, 4.0, "centred horizontally")
	assert_almost_eq(float(bounds.get_center().y), center.y, 0.15 * bounds.size.y + 2.0, "centred vertically")
	var font_px: float = map.get_annotation(_top_id(map), hex).text_height(map.layout) * settings.scale
	assert_gt(bounds.size.x, font_px * 2.0, "six capitals are wider than two ems")
	assert_true(_has_color(image, ORANGE), "fill in the label colour")
	assert_true(_has_color(image, Color.BLACK), "outline")


func test_label_goes_below_its_marker() -> void:
	var map := _map()
	var hex := Vector2i(1, 1)
	var annotation := MapAnnotation.new("Ford", MapAnnotation.Marker.CIRCLE, ORANGE, 1.0)
	map.set_annotation(_top_id(map), hex, annotation)
	var settings := _settings(2.0)
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	var center: Vector2 = _center(map, hex, settings)
	var marker_bottom: float = center.y + annotation.marker_radius(map.layout) * settings.scale
	var below := Rect2i(0, ceili(marker_bottom) + 2, image.get_width(), image.get_height())
	assert_ne(_opaque_bounds(image, below).size, Vector2i.ZERO, "text under the marker")


func test_hidden_layers_and_option_off_draw_nothing() -> void:
	var map := _map()
	map.set_annotation(_top_id(map), Vector2i(1, 1), MapAnnotation.new("A", MapAnnotation.Marker.STAR))
	var settings := _settings()
	settings.show_annotations = false
	assert_eq(_opaque_bounds(MapImageRenderer.new().render(map, _registry, settings)).size, Vector2i.ZERO)
	settings.show_annotations = true
	map.set_layer_visible(_top_id(map), false)
	assert_eq(_opaque_bounds(MapImageRenderer.new().render(map, _registry, settings)).size, Vector2i.ZERO)


func test_tiny_labels_are_skipped() -> void:
	var map := _map()
	var painter := AnnotationPainter.new()
	var image := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	var annotation := MapAnnotation.new("tiny", MapAnnotation.Marker.NONE, ORANGE, MapAnnotation.MIN_SIZE)
	assert_eq(painter.add_text(annotation, map.layout, 0.1, Vector2(32, 32)), 0)
	assert_true(painter.blend(image, func() -> bool: return false))
	assert_eq(_opaque_bounds(image).size, Vector2i.ZERO)


func test_export_is_deterministic() -> void:
	var map := _map()
	map.set_annotation(_top_id(map), Vector2i(1, 1), MapAnnotation.new("Old Mill — ñ", MapAnnotation.Marker.STAR, ORANGE, 1.5))
	map.set_annotation(_top_id(map), Vector2i(3, 2), MapAnnotation.new("", MapAnnotation.Marker.CROSS, Color.RED))
	var first: Image = MapImageRenderer.new().render(map, _registry, _settings(1.5))
	var second: Image = MapImageRenderer.new().render(map, _registry, _settings(1.5))
	assert_eq(first.get_data(), second.get_data())
