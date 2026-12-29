extends GutTest
## MapImageRenderer: image size and limits, layer order and visibility, placeholders,
## sprites, seams between hexes (both orientations), grid lines, PNG output.

const RED: Color = Color(1, 0, 0)
const BLUE: Color = Color(0, 0, 1)
const PNG_PATH: String = "user://test_map_image_renderer.png"
const ORIENTATIONS: Array[HexLayout.HexOrientation] = [
	HexLayout.HexOrientation.POINTY_TOP, HexLayout.HexOrientation.FLAT_TOP,
]

var _registry: TerrainRegistry


func before_each() -> void:
	_registry = TerrainRegistry.new()
	for entry: Array in [[&"red", RED], [&"blue", BLUE]]:
		var definition := TerrainDefinition.new()
		definition.id = entry[0]
		definition.color = entry[1]
		_registry.register(definition)


func after_each() -> void:
	if FileAccess.file_exists(PNG_PATH):
		DirAccess.remove_absolute(PNG_PATH)


func _map(width: int, height: int, orientation := HexLayout.HexOrientation.POINTY_TOP) -> MapData:
	var map := MapData.new(HexGrid.new(width, height), HexLayout.new(orientation, Vector2(10, 10)))
	map.add_layer("Base")
	map.add_layer("Top")
	return map


func _settings(scale: float = 1.0, transparent: bool = true) -> MapImageRenderer.Settings:
	var settings := MapImageRenderer.Settings.new()
	settings.scale = scale
	if transparent:
		settings.background = Color.TRANSPARENT
	return settings


## Returns the output pixel holding map-space [param point].
func _pixel(map: MapData, settings: MapImageRenderer.Settings, point: Vector2) -> Vector2i:
	var origin: Vector2 = Vector2.ONE * settings.margin - MapImageRenderer.map_bounds(map).position * settings.scale
	var p: Vector2 = origin + point * settings.scale
	return Vector2i(floori(p.x), floori(p.y))


func _color_at(image: Image, map: MapData, settings: MapImageRenderer.Settings, point: Vector2) -> Color:
	var pixel: Vector2i = _pixel(map, settings, point)
	return image.get_pixelv(pixel)


## Compares within 8-bit rounding.
func _assert_color(actual: Color, expected: Color, message: String) -> void:
	var close: bool = absf(actual.r - expected.r) < 0.005 and absf(actual.g - expected.g) < 0.005 \
		and absf(actual.b - expected.b) < 0.005 and absf(actual.a - expected.a) < 0.005
	assert_true(close, "%s: expected %s, got %s" % [message, expected, actual])


# --- Size -----------------------------------------------------------------------------------

func test_output_size_follows_map_bounds_scale_and_margin() -> void:
	var map := _map(10, 6)
	var settings := _settings(0.5)
	settings.margin = 7
	var bounds: Vector2 = MapImageRenderer.map_bounds(map).size
	var expected := Vector2i(ceili(bounds.x * 0.5) + 14, ceili(bounds.y * 0.5) + 14)
	assert_eq(MapImageRenderer.output_size(map, settings), expected)
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	assert_eq(image.get_size(), expected)


func test_too_large_images_are_refused_and_max_scale_fits() -> void:
	var map := _map(1000, 1000)
	var renderer := MapImageRenderer.new()
	assert_null(renderer.render(map, _registry, _settings(1.0)))
	assert_string_contains(renderer.last_error, "Lower the scale")
	var fitted := _settings(MapImageRenderer.max_scale(map))
	assert_true(MapImageRenderer.is_size_allowed(MapImageRenderer.output_size(map, fitted)))
	assert_false(MapImageRenderer.is_size_allowed(MapImageRenderer.output_size(map, _settings(fitted.scale * 1.01))))


# --- Content --------------------------------------------------------------------------------

func test_background_and_transparency() -> void:
	var map := _map(1, 1)
	var opaque := _settings(2.0, false)
	opaque.background = Color(0.2, 0.3, 0.4)
	var image: Image = MapImageRenderer.new().render(map, _registry, opaque)
	_assert_color(image.get_pixel(0, 0), Color(0.2, 0.3, 0.4), "background colour")
	image = MapImageRenderer.new().render(map, _registry, _settings(2.0))
	assert_eq(image.get_pixel(0, 0).a, 0.0, "transparent background")


func test_layers_draw_bottom_first_and_hidden_layers_are_skipped() -> void:
	var map := _map(3, 3)
	var layers: Array[MapLayer] = map.get_layers()
	var hex := Vector2i(0, 1)
	map.fill_layer(layers[0].id, MapCell.new(&"red"))
	map.set_cell(layers[1].id, hex, MapCell.new(&"blue"))
	var settings := _settings(2.0)
	var center: Vector2 = map.layout.hex_to_pixel(hex)
	var other: Vector2 = map.layout.hex_to_pixel(Vector2i(1, 1))
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	_assert_color(_color_at(image, map, settings, center), BLUE, "top layer covers the base")
	_assert_color(_color_at(image, map, settings, other), RED, "base shows where top is empty")
	map.set_layer_visible(layers[1].id, false)
	image = MapImageRenderer.new().render(map, _registry, settings)
	_assert_color(_color_at(image, map, settings, center), RED, "hidden layer not exported")


func test_unknown_terrain_uses_the_magenta_placeholder() -> void:
	var map := _map(1, 1)
	map.set_cell(map.get_layers()[0].id, Vector2i.ZERO, MapCell.new(&"gone"))
	var settings := _settings(2.0)
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	_assert_color(_color_at(image, map, settings, Vector2.ZERO), Color(1, 0, 1), "placeholder")


func test_sprites_and_variants_are_drawn() -> void:
	var registry := TerrainRegistry.create_starter()
	var map := _map(1, 1)
	var base: int = map.get_layers()[0].id
	var settings := _settings(2.0)
	var images: Array[Image] = []
	for variant: int in 2:
		map.set_cell(base, Vector2i.ZERO, MapCell.new(&"forest", variant))
		images.append(MapImageRenderer.new().render(map, registry, settings))
	assert_ne(images[0].get_data(), images[1].get_data(), "variants differ")
	var colours: Dictionary = {}
	for y: int in range(0, images[0].get_height(), 3):
		for x: int in range(0, images[0].get_width(), 3):
			var c: Color = images[0].get_pixel(x, y)
			if c.a > 0.99:
				colours[c.to_rgba32()] = true
	assert_gt(colours.size(), 10, "a sprite, not a flat colour")


func test_no_seams_between_neighbours_in_either_orientation() -> void:
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		for scale: float in [0.37, 1.0, 1.3]:
			var map := _map(6, 5, orientation)
			map.fill_layer(map.get_layers()[0].id, MapCell.new(&"red"))
			var settings := _settings(scale)
			var image: Image = MapImageRenderer.new().render(map, _registry, settings)
			var gaps: int = 0
			for hex: Vector2i in map.grid.cells():
				for i: int in 6:
					var mid: Vector2 = map.layout.hex_to_pixel(hex) \
						+ (map.layout.corner_offset(i) + map.layout.corner_offset((i + 1) % 6)) / 2.0
					var pixel: Vector2i = _pixel(map, settings, mid)
					if Rect2i(Vector2i.ZERO, image.get_size()).has_point(pixel) and image.get_pixelv(pixel).a < 0.99:
						# Only edges shared with a neighbour inside the map must be covered.
						var neighbour: Vector2i = map.layout.pixel_to_hex(mid + (mid - map.layout.hex_to_pixel(hex)) * 0.2)
						if map.grid.contains(neighbour):
							gaps += 1
			assert_eq(gaps, 0, "no gaps: orientation %d, scale %.2f" % [orientation, scale])


func test_grid_lines_on_edges_not_centres() -> void:
	var map := _map(3, 3)
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"red"))
	var settings := _settings(3.0)
	settings.show_grid = true
	settings.grid_color = Color(0, 1, 0)
	var image: Image = MapImageRenderer.new().render(map, _registry, settings)
	var hex := Vector2i(0, 1)
	var center: Vector2 = map.layout.hex_to_pixel(hex)
	_assert_color(_color_at(image, map, settings, center), RED, "centre keeps the terrain")
	var mid: Vector2 = center + (map.layout.corner_offset(0) + map.layout.corner_offset(1)) / 2.0
	var pixel: Vector2i = _pixel(map, settings, mid)
	var found: bool = false
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if image.get_pixelv(pixel + Vector2i(dx, dy)).is_equal_approx(Color(0, 1, 0)):
				found = true
	assert_true(found, "grid colour on the edge")


func test_rendering_is_deterministic_and_writes_png() -> void:
	var map := _map(8, 6, HexLayout.HexOrientation.FLAT_TOP)
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"blue"))
	map.set_cell(map.get_layers()[1].id, Vector2i(2, 2), MapCell.new(&"red"))
	var settings := _settings(1.5, false)
	settings.show_grid = true
	var first: Image = MapImageRenderer.new().render(map, _registry, settings)
	var second: Image = MapImageRenderer.new().render(map, _registry, settings)
	assert_eq(first.get_data(), second.get_data())
	assert_eq(MapImageRenderer.new().export_png(map, _registry, settings, PNG_PATH), "")
	var loaded := Image.load_from_file(PNG_PATH)
	assert_eq(loaded.get_size(), first.get_size())
	loaded.convert(Image.FORMAT_RGBA8)
	assert_eq(loaded.get_data(), first.get_data(), "PNG is lossless")


func test_png_write_failure_is_reported() -> void:
	var map := _map(2, 2)
	var error: String = MapImageRenderer.new().export_png(map, _registry, _settings(), "user://no_such_dir/x/out.png")
	assert_ne(error, "")


# --- Background export ----------------------------------------------------------------------

func test_thread_renders_the_prepared_copy() -> void:
	var map := _map(8, 6)
	var base: int = map.get_layers()[0].id
	map.fill_layer(base, MapCell.new(&"blue"))
	map.set_annotation(base, Vector2i(1, 1), MapAnnotation.new("Ab", MapAnnotation.Marker.STAR))
	var settings := _settings(1.5)
	var expected: Image = MapImageRenderer.new().render(map, _registry, settings)
	var renderer := MapImageRenderer.new()
	assert_true(renderer.prepare(map, _registry, settings))
	assert_eq(renderer.progress(), 0.0)
	map.fill_layer(base, MapCell.new(&"red"))
	map.set_annotation(base, Vector2i(1, 1), null)
	var thread := Thread.new()
	thread.start(renderer.render_prepared)
	var image: Image = thread.wait_to_finish()
	assert_eq(image.get_data(), expected.get_data(), "later edits don't show")
	assert_eq(renderer.progress(), 1.0)


func test_cancelled_export_writes_nothing() -> void:
	var map := _map(4, 4)
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"red"))
	var renderer := MapImageRenderer.new()
	renderer.prepare(map, _registry, _settings())
	renderer.cancel()
	assert_eq(renderer.write_png(PNG_PATH), "")
	assert_true(renderer.is_cancelled())
	assert_false(FileAccess.file_exists(PNG_PATH))


func test_cancel_after_the_file_is_written_has_no_effect() -> void:
	var renderer := MapImageRenderer.new()
	renderer.prepare(_map(2, 2), _registry, _settings())
	assert_eq(renderer.write_png(PNG_PATH), "")
	renderer.cancel()
	assert_false(renderer.is_cancelled())
	assert_true(FileAccess.file_exists(PNG_PATH))
