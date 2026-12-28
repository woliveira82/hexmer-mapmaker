extends GutTest
## Objects and sprite placement: per-hex rotation / mirroring, the object render pass on
## screen and in PNG export, starter objects, and placement fields in sprite pack manifests.

const PACK_DIR: String = "user://test_object_placement_pack"


func after_all() -> void:
	if DirAccess.dir_exists_absolute(PACK_DIR):
		for file: String in DirAccess.get_files_at(PACK_DIR):
			DirAccess.remove_absolute(PACK_DIR.path_join(file))
		DirAccess.remove_absolute(PACK_DIR)


## A solid-colour texture, optionally with a transparent border of [param border] pixels.
func _texture(color: Color, size: int = 16, border: int = 0) -> Texture2D:
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.fill_rect(Rect2i(border, border, size - border * 2, size - border * 2), color)
	return ImageTexture.create_from_image(image)


func _definition(id: StringName, color: Color, kind: TerrainDefinition.Kind = TerrainDefinition.Kind.TERRAIN) -> TerrainDefinition:
	var definition := TerrainDefinition.new()
	definition.id = id
	definition.color = color
	definition.kind = kind
	return definition


# --- Placement ------------------------------------------------------------------------------

func test_placement_is_zero_without_randomness() -> void:
	var definition := _definition(&"plain", Color.WHITE)
	for q: int in range(-5, 5):
		assert_eq(definition.placement_index(Vector2i(q, 3)), 0)


func test_placement_is_fixed_per_hex_and_uses_all_options() -> void:
	var definition := _definition(&"rocky", Color.WHITE)
	definition.random_rotation = true
	definition.random_flip = true
	var seen: Dictionary[int, bool] = {}
	for q: int in range(-20, 20):
		for r: int in range(-20, 20):
			var index: int = definition.placement_index(Vector2i(q, r))
			assert_eq(index, definition.placement_index(Vector2i(q, r)), "same hex, same placement")
			seen[index] = true
	assert_eq(seen.size(), 12, "6 rotations × 2 mirror states all occur")
	assert_eq(TerrainDefinition.hex_hash(Vector2i(3, -7)), TerrainDefinition.hex_hash(Vector2i(3, -7)))
	assert_ne(TerrainDefinition.hex_hash(Vector2i(3, -7)), TerrainDefinition.hex_hash(Vector2i(-7, 3)))


func test_rotation_only_and_flip_only() -> void:
	var rotating := _definition(&"r", Color.WHITE)
	rotating.random_rotation = true
	var flipping := _definition(&"f", Color.WHITE)
	flipping.random_flip = true
	for q: int in 30:
		assert_lt(rotating.placement_index(Vector2i(q, q * 2)), 6)
		assert_true(flipping.placement_index(Vector2i(q, q * 2)) in [0, 6])


func test_placement_transform() -> void:
	assert_eq(TerrainDefinition.placement_transform(0), Transform2D.IDENTITY)
	var rotated: Vector2 = TerrainDefinition.placement_transform(1) * Vector2.RIGHT
	assert_almost_eq(rotated, Vector2.from_angle(TAU / 6.0), Vector2(0.0001, 0.0001))
	var mirrored: Vector2 = TerrainDefinition.placement_transform(6) * Vector2(1, 2)
	assert_almost_eq(mirrored, Vector2(-1, 2), Vector2(0.0001, 0.0001))


# --- Starter objects ------------------------------------------------------------------------

func test_starter_objects() -> void:
	var registry := TerrainRegistry.create_starter()
	for id: StringName in [&"house", &"town", &"castle", &"ruins", &"rocks", &"pine_trees"]:
		var definition: TerrainDefinition = registry.get_definition(id)
		assert_not_null(definition, str(id))
		assert_true(definition.is_object(), "%s is an object" % id)
		assert_eq(definition.variants.size(), 2)
		assert_true(definition.random_flip)
		assert_false(definition.random_rotation, "sprites with a ground line aren't rotated")
	assert_false(registry.get_definition(&"grassland").is_object())
	assert_eq(registry.ids_in_category("Settlements").size(), 4)


# --- On screen ------------------------------------------------------------------------------

func _map_with(registry: TerrainRegistry) -> MapData:
	var map := MapData.create_default(HexGrid.new(4, 4), HexLayout.new(HexLayout.HexOrientation.POINTY_TOP, Vector2(10, 10)))
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"grass"))
	return map


func _chunk(map: MapData, registry: TerrainRegistry, object_pass: bool) -> TerrainChunk:
	var chunk := TerrainChunk.new()
	chunk.object_pass = object_pass
	chunk.setup(map, registry, Rect2i(0, 0, 16, 16))
	autofree(chunk)
	return chunk


func _registry_with_object(scale: float = 1.0, offset: Vector2 = Vector2.ZERO) -> TerrainRegistry:
	var registry := TerrainRegistry.new()
	var grass := _definition(&"grass", Color.GREEN)
	grass.variants = [_texture(Color.GREEN)] as Array[Texture2D]
	registry.register(grass)
	var tower := _definition(&"tower", Color.RED, TerrainDefinition.Kind.OBJECT)
	tower.variants = [_texture(Color.RED, 16, 4)] as Array[Texture2D]
	tower.sprite_scale = scale
	tower.sprite_offset = offset
	registry.register(tower)
	registry.register(_definition(&"marker", Color.YELLOW, TerrainDefinition.Kind.OBJECT))
	return registry


func test_objects_draw_in_the_object_pass_only() -> void:
	var registry := _registry_with_object(0.5, Vector2(0, -0.2))
	var map := _map_with(registry)
	var objects: int = map.get_layers()[4].id
	map.set_cell(objects, Vector2i(1, 1), MapCell.new(&"tower"))
	map.set_cell(objects, Vector2i(2, 1), MapCell.new(&"marker"))
	var ground: Array[TerrainChunk.Batch] = _chunk(map, registry, false).build_batches()
	assert_eq(ground.size(), 1, "only the grass batch")
	assert_eq(ground[0].hex_count(), 16)
	var batches: Array[TerrainChunk.Batch] = _chunk(map, registry, true).build_batches()
	assert_eq(batches.size(), 2, "tower sprite + placeholder marker")
	var tower: TerrainChunk.Batch = batches[0] if batches[0].texture != null else batches[1]
	var marker: TerrainChunk.Batch = batches[1] if tower == batches[0] else batches[0]
	assert_eq(tower.points.size(), 4, "a quad")
	var center: Vector2 = map.layout.hex_to_pixel(Vector2i(1, 1)) + Vector2(0, -2)
	assert_almost_eq(tower.points[0], center + Vector2(-5, -5), Vector2(0.001, 0.001),
		"scale 0.5 of the 2·size square, lifted by 0.2 size")
	assert_almost_eq(tower.points[2], center + Vector2(5, 5), Vector2(0.001, 0.001))
	assert_eq(tower.uvs[0], Vector2(0, 0))
	assert_eq(marker.points.size(), 6, "no sprite: a small hexagon")
	assert_eq(marker.colors[0], Color.YELLOW)
	assert_almost_eq((marker.points[0] - map.layout.hex_to_pixel(Vector2i(2, 1))).length(), 5.0, 0.001,
		"half-size placeholder")


func test_object_pass_skips_unknown_ids() -> void:
	var registry := _registry_with_object()
	var map := _map_with(registry)
	map.set_cell(map.get_layers()[4].id, Vector2i(0, 0), MapCell.new(&"no_such_thing"))
	assert_eq(_chunk(map, registry, true).build_batches().size(), 0)
	var ground: Array[TerrainChunk.Batch] = _chunk(map, registry, false).build_batches()
	assert_eq(ground.size(), 2, "unknown IDs keep their magenta placeholder in the ground pass")


func test_rotated_terrain_uvs_are_the_corners_shifted() -> void:
	var registry := TerrainRegistry.new()
	var rocky := _definition(&"grass", Color.GRAY)
	rocky.variants = [_texture(Color.GRAY)] as Array[Texture2D]
	rocky.random_rotation = true
	registry.register(rocky)
	var map := _map_with(registry)
	var batch: TerrainChunk.Batch = _chunk(map, registry, false).build_batches()[0]
	var hexes: Array[Vector2i] = map.grid.cells_in_offset_rect(Rect2i(0, 0, 4, 4))
	var plain: PackedVector2Array = TerrainChunk._corner_uvs(_corner_offsets(map), map.layout.hex_size, 0)
	var rotated_seen: bool = false
	for i: int in hexes.size():
		var steps: int = rocky.placement_index(hexes[i])
		rotated_seen = rotated_seen or steps != 0
		for corner: int in 6:
			# Rotating by k × 60° maps each hex corner onto another corner.
			var expected: Vector2 = plain[posmod(corner - steps, 6)]
			assert_almost_eq(batch.uvs[i * 6 + corner], expected, Vector2(0.0001, 0.0001))
	assert_true(rotated_seen)


func _corner_offsets(map: MapData) -> PackedVector2Array:
	var offsets := PackedVector2Array()
	for i: int in 6:
		offsets.append(map.layout.corner_offset(i))
	return offsets


func test_low_detail_ignores_objects() -> void:
	var registry := _registry_with_object()
	var map := _map_with(registry)
	map.set_cell(map.get_layers()[4].id, Vector2i(0, 0), MapCell.new(&"tower"))
	var renderer := TerrainRenderer.new()
	add_child_autofree(renderer)
	renderer.set_map(map, registry)
	renderer.set_view(Rect2(-1e6, -1e6, 2e6, 2e6), 0.01)
	var low: LowDetailTerrain = renderer.get_low_detail_view()
	low.flush()
	assert_eq(low.get_palette_color(MapCell.terrain_index(&"tower")).a, 0.0, "objects are transparent: the terrain below shows")
	assert_eq(low.get_palette_color(MapCell.terrain_index(&"grass")), Color.GREEN)


func test_renderer_adds_object_chunks_after_ground_chunks() -> void:
	var renderer := TerrainRenderer.new()
	add_child_autofree(renderer)
	var registry := _registry_with_object()
	renderer.set_map(MapData.create_default(HexGrid.new(40, 20), HexLayout.new()), registry)
	var ground: Array[TerrainChunk] = renderer.get_chunks()
	var objects: Array[TerrainChunk] = renderer.get_object_chunks()
	assert_eq(ground.size(), 6)
	assert_eq(objects.size(), 6)
	var last_ground: int = 0
	for chunk: TerrainChunk in ground:
		assert_false(chunk.object_pass)
		last_ground = maxi(last_ground, chunk.get_index())
	for chunk: TerrainChunk in objects:
		assert_true(chunk.object_pass)
		assert_gt(chunk.get_index(), last_ground, "object chunks draw on top")


# --- Export ---------------------------------------------------------------------------------

func _export(map: MapData, registry: TerrainRegistry) -> Image:
	var settings := MapImageRenderer.Settings.new()
	settings.background = Color.BLACK
	return MapImageRenderer.new().render(map, registry, settings)


func _pixel_at_hex(map: MapData, image: Image, hex: Vector2i, shift: Vector2 = Vector2.ZERO) -> Color:
	var p: Vector2 = map.layout.hex_to_pixel(hex) - MapImageRenderer.map_bounds(map).position + shift
	return image.get_pixelv(Vector2i(p))


func test_export_draws_objects_above_all_terrain() -> void:
	var registry := _registry_with_object(2.0)
	# Nearly opaque to the edge, so the scale-2 sprite clearly covers the neighbouring hex.
	registry.get_definition(&"tower").variants = [_texture(Color.RED, 16, 1)] as Array[Texture2D]
	var water := _definition(&"water", Color.BLUE)
	water.variants = [_texture(Color.BLUE)] as Array[Texture2D]
	registry.register(water)
	var map := _map_with(registry)
	var layers: Array[MapLayer] = map.get_layers()
	map.set_cell(layers[4].id, Vector2i(1, 1), MapCell.new(&"tower"))
	map.set_cell(layers[5].id, Vector2i(1, 1), MapCell.new(&"water"))
	map.set_cell(layers[5].id, Vector2i(2, 1), MapCell.new(&"water"))
	var image: Image = _export(map, registry)
	assert_eq(_pixel_at_hex(map, image, Vector2i(1, 1)), Color.RED,
		"object above a terrain cell on a higher layer")
	assert_eq(_pixel_at_hex(map, image, Vector2i(2, 1), Vector2(-map.layout.hex_size.x * 0.6, 0)), Color.RED,
		"a scale-2 object reaches over its neighbour's terrain")
	assert_eq(_pixel_at_hex(map, image, HexCoordinates.even_r_to_axial(Vector2i(3, 3))), Color.GREEN, "terrain elsewhere")


func test_export_object_placeholder_and_offset() -> void:
	var registry := _registry_with_object(1.0, Vector2(0.5, 0))
	var map := _map_with(registry)
	map.set_cell(map.get_layers()[4].id, Vector2i(2, 2), MapCell.new(&"marker"))
	map.set_cell(map.get_layers()[4].id, Vector2i(0, 2), MapCell.new(&"tower"))
	var image: Image = _export(map, registry)
	assert_eq(_pixel_at_hex(map, image, Vector2i(2, 2)), Color.YELLOW)
	assert_eq(_pixel_at_hex(map, image, Vector2i(2, 2), Vector2(4.5, 0)), Color.GREEN, "small hexagon only")
	assert_eq(_pixel_at_hex(map, image, Vector2i(0, 2), Vector2(9, 0)), Color.RED, "offset half a hex right")


func test_export_rotation_matches_and_is_deterministic() -> void:
	var registry := TerrainRegistry.new()
	var striped := _definition(&"grass", Color.WHITE)
	var image := Image.create_empty(20, 20, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	image.fill_rect(Rect2i(0, 0, 20, 10), Color.BLACK)  # Top half black.
	striped.variants = [ImageTexture.create_from_image(image)] as Array[Texture2D]
	striped.random_rotation = true
	striped.random_flip = true
	registry.register(striped)
	var map := MapData.create_default(HexGrid.new(6, 6), HexLayout.new(HexLayout.HexOrientation.POINTY_TOP, Vector2(10, 10)))
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"grass"))
	var first: Image = _export(map, registry)
	assert_eq(first.get_data(), _export(map, registry).get_data(), "same map, same pixels")
	for hex: Vector2i in map.grid.cells_in_offset_rect(Rect2i(0, 0, 6, 6)):
		var placement: int = striped.placement_index(hex)
		# Where the sprite's top (black) half ends up after the transform.
		var up: Vector2 = TerrainDefinition.placement_transform(placement) * Vector2(0, -5)
		assert_lt(_pixel_at_hex(map, first, hex, up).r, 0.2, "hex %s placement %d" % [hex, placement])
		assert_gt(_pixel_at_hex(map, first, hex, -up).r, 0.8, "hex %s placement %d" % [hex, placement])


# --- Pack manifests -------------------------------------------------------------------------

func test_manifest_placement_fields() -> void:
	DirAccess.make_dir_recursive_absolute(PACK_DIR)
	var sprite := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	sprite.fill(Color.RED)
	sprite.save_png(PACK_DIR.path_join("tower_0.png"))
	var file := FileAccess.open(PACK_DIR.path_join(SpritePack.MANIFEST_FILE), FileAccess.WRITE)
	file.store_string(JSON.stringify({"terrains": [
		{"id": "tower", "kind": "object", "scale": 0.75, "offset": [0, -0.25], "random_flip": true},
		{"id": "house", "random_rotation": true},
		{"id": "bad", "kind": "building", "scale": 9, "offset": [0], "random_flip": "yes", "color": "#ffffff"},
	]}))
	file.close()
	var pack := SpritePack.load_folder(PACK_DIR)
	assert_true(pack.ok(), pack.error)
	assert_eq(pack.warnings.size(), 4, str(pack.warnings))
	var registry := TerrainRegistry.create_starter()
	registry.apply_pack(pack)
	var tower: TerrainDefinition = registry.get_definition(&"tower")
	assert_true(tower.is_object())
	assert_eq(tower.sprite_scale, 0.75)
	assert_eq(tower.sprite_offset, Vector2(0, -0.25))
	assert_true(tower.random_flip)
	assert_false(tower.random_rotation)
	var house: TerrainDefinition = registry.get_definition(&"house")
	assert_true(house.random_rotation, "re-skin sets the field it names")
	assert_true(house.is_object(), "and keeps the rest")
	assert_eq(house.sprite_scale, 0.9)
	var bad: TerrainDefinition = registry.get_definition(&"bad")
	assert_false(bad.is_object(), "invalid fields are ignored")
	assert_eq(bad.sprite_scale, 1.0)
