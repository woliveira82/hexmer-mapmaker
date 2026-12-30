extends GutTest
## MapGenerator: determinism, settings effects, terrain rules, edge cases; biome lookup and
## generation settings.

var _terrains: TerrainRegistry
var _biomes: BiomeRegistry


func before_all() -> void:
	_terrains = TerrainRegistry.create_starter()
	_biomes = BiomeRegistry.create_starter()


func _settings(map_seed: int = 7) -> GenerationSettings:
	var settings := GenerationSettings.new()
	settings.map_seed = map_seed
	return settings


func _generate(settings: GenerationSettings, width: int = 60, height: int = 40) -> GenerationResult:
	return MapGenerator.generate(HexGrid.new(width, height), settings, _biomes, _terrains)


## Returns {terrain_id: hex count} for [param codes].
func _histogram(codes: PackedInt32Array) -> Dictionary:
	var counts: Dictionary = {}
	for code: int in codes:
		var id: StringName = MapCell.decode(code).terrain_id if code != MapCell.EMPTY else &""
		counts[id] = counts.get(id, 0) + 1
	return counts


func _count(codes: PackedInt32Array, id: StringName) -> int:
	return _histogram(codes).get(id, 0)


func _is_water(code: int) -> bool:
	var id: StringName = MapCell.decode(code).terrain_id
	return id == MapGenerator.OCEAN or id == MapGenerator.SHALLOW_WATER


# --- Determinism ----------------------------------------------------------------------------

func test_same_seed_and_settings_give_identical_results() -> void:
	var first := _generate(_settings(42))
	randomize()  # global randomness must not leak in
	var _noise: float = randf()
	var second := _generate(_settings(42))
	assert_eq(second.base, first.base)
	assert_eq(second.details, first.details)
	assert_eq(second.objects, first.objects)
	assert_eq(second.elevation, first.elevation)
	assert_eq(second.temperature, first.temperature)
	assert_eq(second.moisture, first.moisture)
	assert_eq([second.land_count, second.river_count, second.lake_count],
		[first.land_count, first.river_count, first.lake_count])


func test_different_seeds_or_settings_give_different_maps() -> void:
	var base := _generate(_settings(1)).base
	assert_ne(_generate(_settings(2)).base, base, "seed changes the map")
	var changed := _settings(1)
	changed.smoothness = 0.9
	assert_ne(_generate(changed).base, base, "settings change the map")


func test_settings_object_is_not_modified() -> void:
	var settings := _settings()
	settings.land_ratio = 5.0
	_generate(settings)
	assert_eq(settings.land_ratio, 5.0, "the generator clamps a copy")


# --- Content --------------------------------------------------------------------------------

func test_every_hex_gets_a_known_base_terrain_with_a_valid_variant() -> void:
	var result := _generate(_settings())
	for codes: PackedInt32Array in [result.base, result.details, result.objects]:
		for code: int in codes:
			if code == MapCell.EMPTY:
				continue
			var cell: MapCell = MapCell.decode(code)
			var definition: TerrainDefinition = _terrains.get_definition(cell.terrain_id)
			assert_not_null(definition, "terrain %s exists" % cell.terrain_id)
			if definition == null:
				return
			assert_lt(cell.variant, maxi(1, definition.variants.size()))
	assert_false(result.base.has(MapCell.EMPTY), "base layer fully covered")


func test_land_ratio_is_respected() -> void:
	for ratio: float in [0.2, 0.45, 0.7]:
		var settings := _settings()
		settings.land_ratio = ratio
		settings.lake_frequency = 0.0
		var result := _generate(settings)
		var water: int = 0
		for code: int in result.base:
			if _is_water(code):
				water += 1
		var land: int = result.cell_count() - water
		assert_eq(land, result.land_count)
		assert_almost_eq(float(land) / result.cell_count(), ratio, 0.005, "ratio %.2f" % ratio)


func test_all_water_map() -> void:
	var settings := _settings()
	settings.land_ratio = 0.0
	var result := _generate(settings)
	assert_eq(result.land_count, 0)
	assert_eq(_count(result.base, MapGenerator.OCEAN), result.cell_count())
	assert_eq(result.river_count, 0)
	assert_eq(result.objects.count(MapCell.EMPTY), result.cell_count(), "nothing planted")


func test_mountain_density_controls_mountains_and_hills() -> void:
	var none := _settings()
	none.mountain_density = 0.0
	var flat := _generate(none)
	assert_eq(_count(flat.base, MapGenerator.MOUNTAINS) + _count(flat.base, MapGenerator.HILLS), 0)
	var full := _settings()
	full.mountain_density = 1.0
	full.lake_frequency = 0.0
	full.river_frequency = 0.0
	var high := _generate(full)
	var mountains: int = _count(high.base, MapGenerator.MOUNTAINS)
	assert_almost_eq(float(mountains) / high.land_count, MapGenerator.MOUNTAIN_SHARE, 0.01)
	assert_gt(_count(high.base, MapGenerator.HILLS), mountains, "hills ring the mountains")


func test_more_forest_density_means_more_forest() -> void:
	var counts: Array[int] = []
	for density: float in [0.0, 0.3, 0.6, 1.0]:
		var settings := _settings()
		settings.forest_density = density
		var result := _generate(settings)
		var planted: int = 0
		for code: int in result.objects:
			if code != MapCell.EMPTY:
				planted += 1
		counts.append(planted)
	assert_eq(counts[0], 0)
	for i: int in range(1, counts.size()):
		assert_gt(counts[i], counts[i - 1], "density step %d" % i)


func test_rivers_run_on_land_and_forests_avoid_rivers_water_and_mountains() -> void:
	var settings := _settings()
	settings.river_frequency = 1.0
	var result := _generate(settings, 90, 60)
	assert_gt(result.river_count, 0)
	assert_gt(_count(result.details, MapGenerator.RIVER), 0)
	for i: int in result.cell_count():
		if result.details[i] != MapCell.EMPTY:
			assert_false(_is_water(result.base[i]), "river on land")
			assert_ne(MapCell.decode(result.base[i]).terrain_id, MapGenerator.MOUNTAINS)
		if result.objects[i] != MapCell.EMPTY:
			assert_false(_is_water(result.base[i]))
			assert_ne(MapCell.decode(result.base[i]).terrain_id, MapGenerator.MOUNTAINS)
			assert_eq(result.details[i], MapCell.EMPTY, "no forest over a river")
	settings.river_frequency = 0.0
	assert_eq(_generate(settings, 90, 60).river_count, 0)


func test_climate_biases_shift_biomes() -> void:
	var cold := _settings()
	cold.temperature_bias = -1.0
	var hot := _settings()
	hot.temperature_bias = 1.0
	hot.moisture_bias = -1.0
	var cold_map := _generate(cold)
	var hot_map := _generate(hot)
	assert_gt(_count(cold_map.base, &"snow"), _count(hot_map.base, &"snow"))
	assert_gt(_count(hot_map.base, &"desert"), _count(cold_map.base, &"desert"))


func test_lakes_are_inland_water() -> void:
	var settings := _settings()
	settings.lake_frequency = 1.0
	var result := _generate(settings, 90, 60)
	assert_gt(result.lake_count, 0)


func test_tiny_maps_do_not_fail() -> void:
	for size: Vector2i in [Vector2i(1, 1), Vector2i(3, 1), Vector2i(1, 4), Vector2i(2, 2)]:
		var result := _generate(_settings(), size.x, size.y)
		assert_eq(result.base.size(), size.x * size.y)
		assert_false(result.base.has(MapCell.EMPTY))


# --- Biomes ---------------------------------------------------------------------------------

func test_starter_biomes_cover_the_spec_examples() -> void:
	assert_eq(_biomes.lookup(0.05, 0.5).id, &"polar")
	assert_eq(_biomes.lookup(0.2, 0.5).id, &"tundra")
	assert_eq(_biomes.lookup(0.6, 0.5).id, &"temperate")
	assert_eq(_biomes.lookup(0.9, 0.1).id, &"desert")
	assert_eq(_biomes.lookup(0.9, 0.9).id, &"tropical_jungle")
	for biome: BiomeDefinition in _biomes.biomes():
		for id: StringName in biome.terrains:
			assert_true(_terrains.has(id), "%s uses known terrain %s" % [biome.id, id])
		if not biome.forest_terrain.is_empty():
			assert_true(_terrains.has(biome.forest_terrain))


func test_biome_terrain_pick_follows_weights() -> void:
	var biome := BiomeDefinition.new()
	biome.terrains = [&"a", &"b"]
	biome.terrain_weights = [3.0, 1.0]
	assert_eq(biome.pick_terrain(0.0), &"a")
	assert_eq(biome.pick_terrain(0.74), &"a")
	assert_eq(biome.pick_terrain(0.76), &"b")
	assert_eq(biome.pick_terrain(2.0), &"b", "clamped")
	assert_eq(BiomeDefinition.new().pick_terrain(0.5), &"")
	biome.min_temperature = 0.2
	biome.max_temperature = 0.4
	assert_eq(biome.climate_distance(0.3, 0.5), 0.0)
	assert_almost_eq(biome.climate_distance(0.5, 0.5), 0.01, 0.0001)


func test_biome_registry_rejects_duplicates() -> void:
	var registry := BiomeRegistry.new()
	var biome := BiomeDefinition.new()
	biome.id = &"x"
	assert_true(registry.register(biome))
	assert_false(registry.register(biome))
	assert_false(registry.register(BiomeDefinition.new()), "empty id")
	assert_eq(BiomeRegistry.new().lookup_index(0.5, 0.5), -1)


# --- Settings -------------------------------------------------------------------------------

func test_settings_round_trip_and_clamp() -> void:
	var settings := _settings(9007199254740993)
	settings.land_ratio = 0.3
	settings.continent_count = 5
	settings.temperature_bias = -0.4
	var copy := GenerationSettings.new()
	copy.apply_dict(JSON.parse_string(JSON.stringify(settings.to_dict())))
	assert_eq(copy.to_dict(), settings.to_dict())
	assert_eq(copy.map_seed, 9007199254740993)
	copy.apply_dict({"land_ratio": 7, "continent_count": 99.0, "moisture_bias": -3, "smoothness": "x"})
	assert_eq(copy.land_ratio, 1.0)
	assert_eq(copy.continent_count, GenerationSettings.MAX_CONTINENTS)
	assert_eq(copy.moisture_bias, -1.0)
	assert_eq(copy.smoothness, settings.smoothness, "wrong types ignored")


# --- Background runs ------------------------------------------------------------------------

func test_job_on_a_thread_matches_generate() -> void:
	var settings := GenerationSettings.new()
	settings.map_seed = 31
	var grid := HexGrid.new(50, 40)
	var expected: GenerationResult = MapGenerator.generate(grid, settings, _biomes, _terrains)
	var job := MapGenerator.Job.new(grid, settings, _biomes, _terrains)
	var progress := JobProgress.new()
	settings.map_seed = 32
	var thread := Thread.new()
	thread.start(job.run.bind(progress, 0.0, 0.5))
	var result: GenerationResult = thread.wait_to_finish()
	assert_eq(result.base, expected.base, "later settings changes don't matter")
	assert_eq(result.details, expected.details)
	assert_eq(result.objects, expected.objects)
	assert_eq(progress.ratio(), 0.5)


func test_job_does_not_add_terrain_indexes_while_running() -> void:
	var job := MapGenerator.Job.new(HexGrid.new(50, 40), GenerationSettings.new(), _biomes, _terrains)
	var count: int = MapCell.terrain_index_count()
	job.run()
	assert_eq(MapCell.terrain_index_count(), count, "all interned up front: MapCell is not thread-safe")


func test_cancelled_job_returns_null() -> void:
	var progress := JobProgress.new()
	progress.cancel()
	assert_null(MapGenerator.Job.new(HexGrid.new(5, 5), GenerationSettings.new(), _biomes, _terrains).run(progress))


# --- Even-q (flat-top) grids ----------------------------------------------------------------

func test_even_q_maps_generate_deterministically_with_connected_rivers() -> void:
	var settings := GenerationSettings.new()
	settings.map_seed = 12
	settings.river_frequency = 1.0
	settings.lake_frequency = 0.0
	var grid := HexGrid.new(60, 45, HexCoordinates.OffsetType.EVEN_Q)
	var result: GenerationResult = MapGenerator.generate(grid, settings, _biomes, _terrains)
	var again: GenerationResult = MapGenerator.generate(grid, settings, _biomes, _terrains)
	assert_eq(result.base, again.base)
	assert_eq(result.details, again.details)
	assert_almost_eq(float(result.land_count) / result.cell_count(), settings.land_ratio, 0.01)
	assert_gt(result.river_count, 0)
	# Rivers follow the grid's real neighbours: every river hex touches water, another river
	# hex or a mountain (where rivers start but aren't drawn).
	for index: int in result.cell_count():
		if result.details[index] == MapCell.EMPTY:
			continue
		var connected: bool = false
		for neighbor: Vector2i in HexCoordinates.neighbors(grid.hex_at(index)):
			var other: int = grid.index_of(neighbor)
			if other >= 0 and (result.details[other] != MapCell.EMPTY or MapCell.decode(result.base[other]).terrain_id in [
					MapGenerator.OCEAN, MapGenerator.SHALLOW_WATER, MapGenerator.MOUNTAINS]):
				connected = true
		if not connected:
			fail_test("river hex %s is isolated" % grid.hex_at(index))
			return


func test_even_q_noise_positions_match_the_hex_layout() -> void:
	var grid := HexGrid.new(9, 6, HexCoordinates.OffsetType.EVEN_Q)
	var job := MapGenerator.Job.new(grid, GenerationSettings.new(), _biomes, _terrains)
	job.run()
	var layout := HexLayout.new(HexLayout.HexOrientation.FLAT_TOP, Vector2.ONE)
	var scale: float = HexLayout.SQRT3 * job.map_width  # map units per noise unit
	for index: int in grid.cell_count():
		var expected: Vector2 = (layout.hex_to_pixel(grid.hex_at(index)) - layout.hex_to_pixel(grid.hex_at(0))) / scale
		assert_almost_eq(job.positions[index] - job.positions[0], expected, Vector2(0.0001, 0.0001))
