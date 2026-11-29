extends GutTest
## GenerationPreview: one pixel per hex, top non-empty layer wins, placeholder colours.

var _terrains: TerrainRegistry


func before_all() -> void:
	_terrains = TerrainRegistry.create_starter()


func _codes(ids: Array[StringName]) -> PackedInt32Array:
	var codes := PackedInt32Array()
	for id: StringName in ids:
		codes.append(MapCell.EMPTY if id.is_empty() else MapCell.encode(MapCell.new(id, 1)))
	return codes


func _color(id: StringName) -> Color:
	var color: Color = _terrains.get_definition(id).color
	return Color8(color.r8, color.g8, color.b8)


func test_top_layer_wins_and_empty_hexes_show_through() -> void:
	var base := _codes([&"grassland", &"water", &"desert", &""])
	var objects := _codes([&"forest", &"", &"", &""])
	var image := GenerationPreview.render(2, 2, [base, objects] as Array[PackedInt32Array], _terrains)
	assert_eq(image.get_size(), Vector2i(2, 2))
	assert_eq(image.get_pixel(0, 0), _color(&"forest"), "upper layer covers")
	assert_eq(image.get_pixel(1, 0), _color(&"water"), "empty upper hex shows the base")
	assert_eq(image.get_pixel(0, 1), _color(&"desert"), "pixels follow grid index order")
	assert_eq(image.get_pixel(1, 1), GenerationPreview.EMPTY_COLOR)


func test_unknown_terrain_uses_the_missing_colour() -> void:
	var image := GenerationPreview.render(1, 1, [_codes([&"no_such_terrain"])] as Array[PackedInt32Array], _terrains)
	assert_eq(image.get_pixel(0, 0), GenerationPreview.MISSING_COLOR)


func test_generated_map_renders_deterministically() -> void:
	var settings := GenerationSettings.new()
	settings.map_seed = 99
	var biomes := BiomeRegistry.create_starter()
	var result := MapGenerator.generate(HexGrid.new(30, 20), settings, biomes, _terrains)
	var layers: Array[PackedInt32Array] = [result.base, result.details, result.objects]
	var first := GenerationPreview.render(30, 20, layers, _terrains)
	var second := GenerationPreview.render(30, 20, layers, _terrains)
	assert_eq(first.get_data(), second.get_data())
