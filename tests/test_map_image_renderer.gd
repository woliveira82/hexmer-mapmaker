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
	assert_null(renderer.render(map, _registry, _settings(1.0)), "too large for one image")
	assert_string_contains(renderer.last_error, "Lower the scale")
	assert_true(MapImageRenderer.is_image_size(MapImageRenderer.output_size(map, _settings(MapImageRenderer.max_image_scale(map)))))
	assert_ne(renderer.export_png(map, _registry, _settings(10.0), PNG_PATH), "", "too large for a file")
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


# --- Strips ---------------------------------------------------------------------------------

## A map with everything that can cross a strip edge: terrain, big shifted and rotated
## objects, grid, labels and markers.
func _busy_map(orientation: HexLayout.HexOrientation) -> MapData:
	var tower := TerrainDefinition.new()
	tower.id = &"tower"
	tower.kind = TerrainDefinition.Kind.OBJECT
	tower.sprite_scale = TerrainDefinition.MAX_SPRITE_SCALE
	tower.sprite_offset = Vector2(0.5, -1.0)
	tower.random_rotation = true
	var sprite := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	sprite.fill(Color(0.1, 0.8, 0.3, 0.6))
	sprite.fill_rect(Rect2i(0, 0, 16, 3), Color.WHITE)
	tower.variants = [ImageTexture.create_from_image(sprite)] as Array[Texture2D]
	_registry.register(tower)
	var map := _map(9, 8, orientation)
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"red"))
	for hex: Vector2i in [Vector2i(1, 1), Vector2i(4, 3), Vector2i(2, 6)]:
		map.set_cell(map.get_layers()[1].id, hex, MapCell.new(&"tower"))
	map.set_annotation(map.get_layers()[1].id, Vector2i(3, 4), MapAnnotation.new("Ab", MapAnnotation.Marker.STAR, BLUE, 3.0))
	return map


func test_strips_join_into_the_same_image() -> void:
	for orientation: HexLayout.HexOrientation in ORIENTATIONS:
		var map := _busy_map(orientation)
		for transparent: bool in [false, true]:
			var settings := _settings(1.7, transparent)
			settings.show_grid = true
			settings.margin = 3
			var expected: Image = MapImageRenderer.new().render(map, _registry, settings)
			for rows: int in [1, 7, 50]:
				var renderer := MapImageRenderer.new()
				renderer.strip_pixels = expected.get_width() * rows
				assert_eq(renderer.export_png(map, _registry, settings, PNG_PATH), "")
				var loaded := Image.load_from_file(PNG_PATH)
				assert_eq(loaded.detect_alpha() != Image.ALPHA_NONE, transparent, "alpha only when transparent")
				loaded.convert(Image.FORMAT_RGBA8)
				assert_eq(loaded.get_size(), expected.get_size())
				assert_true(loaded.get_data() == expected.get_data(),
					"orientation %d, transparent %s, %d rows per strip" % [orientation, transparent, rows])


func test_images_wider_than_the_image_limit_can_be_written() -> void:
	var map := _map(1000, 1)
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"red"))
	map.set_cell(map.get_layers()[1].id, Vector2i(999, 0), MapCell.new(&"blue"))
	var settings := _settings(1.0, false)
	assert_false(MapImageRenderer.is_image_size(MapImageRenderer.output_size(map, settings)))
	assert_eq(MapImageRenderer.new().export_png(map, _registry, settings, PNG_PATH), "")
	var loaded := Image.load_from_file(PNG_PATH)
	assert_eq(loaded.get_size(), MapImageRenderer.output_size(map, settings))
	_assert_color(_color_at(loaded, map, settings, map.layout.hex_to_pixel(Vector2i(998, 0))), RED, "last but one")
	_assert_color(_color_at(loaded, map, settings, map.layout.hex_to_pixel(Vector2i(999, 0))), BLUE, "last hex")


func test_crc32_matches_the_standard_check_value() -> void:
	assert_eq(PngStripWriter.crc32("123456789".to_ascii_buffer()), 0xCBF43926)


func test_strip_writer_with_incompressible_images() -> void:
	# Noise doesn't compress: the worst case for the compressor's buffers. Sizes are below, at
	# and above PngStripWriter.FEED_BYTES (1 MiB; a row is 1024 bytes).
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for height: int in [1, 1023, 1024, 1025, 2500]:
		var bytes := PackedByteArray()
		bytes.resize(341 * 3 * height)
		for i: int in range(0, bytes.size() - 3, 4):
			bytes.encode_u32(i, rng.randi())
		var image := Image.create_from_data(341, height, false, Image.FORMAT_RGB8, bytes)
		var writer := PngStripWriter.new()
		assert_eq(writer.open(PNG_PATH, image.get_size(), true), OK)
		for top: int in range(0, height, 600):
			assert_eq(writer.write_strip(image.get_region(Rect2i(0, top, 341, mini(600, height - top)))), OK)
		assert_eq(writer.finish(), OK)
		var loaded := Image.load_from_file(PNG_PATH)
		assert_true(loaded != null and loaded.get_data() == bytes, "%d rows" % height)


# --- Even-q (flat-top) grids ----------------------------------------------------------------

func test_even_q_hexes_are_drawn_where_the_layout_puts_them() -> void:
	var grid := HexGrid.new(9, 8, HexCoordinates.OffsetType.EVEN_Q)
	var map := MapData.new(grid, HexLayout.new(HexLayout.HexOrientation.FLAT_TOP, Vector2(10, 10)))
	var id: int = map.add_layer("Base").id
	for hex: Vector2i in grid.cells():
		map.set_cell(id, hex, MapCell.new(&"red" if (grid.index_of(hex) * 7) % 3 == 0 else &"blue"))
	var settings := _settings(1.7)
	var expected: Image = MapImageRenderer.new().render(map, _registry, settings)
	for hex: Vector2i in grid.cells():
		var color: Color = RED if map.get_cell(id, hex).terrain_id == &"red" else BLUE
		_assert_color(_color_at(expected, map, settings, map.layout.hex_to_pixel(hex)), color, str(hex))
	var renderer := MapImageRenderer.new()
	renderer.strip_pixels = expected.get_width() * 7
	assert_eq(renderer.export_png(map, _registry, settings, PNG_PATH), "")
	var loaded := Image.load_from_file(PNG_PATH)
	loaded.convert(Image.FORMAT_RGBA8)
	assert_true(loaded.get_data() == expected.get_data(), "strips join")
