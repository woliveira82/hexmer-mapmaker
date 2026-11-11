extends GutTest
## GenerateCommand: applying a generated map as one undo step, Replace vs Keep edits, locked
## layers, recorded settings, and reproducing the last generation after a save/load.

const WIDTH: int = 40
const HEIGHT: int = 30

var _terrains: TerrainRegistry
var _biomes: BiomeRegistry


func before_all() -> void:
	_terrains = TerrainRegistry.create_starter()
	_biomes = BiomeRegistry.create_starter()


func _new_map() -> MapData:
	var map := MapData.create_default(HexGrid.new(WIDTH, HEIGHT), HexLayout.new(HexLayout.HexOrientation.POINTY_TOP, Vector2(16.0, 16.0)))
	map.fill_layer(map.get_layers()[0].id, MapCell.new(&"grassland"))
	return map


func _settings(map_seed: int) -> GenerationSettings:
	var settings := GenerationSettings.new()
	settings.map_seed = map_seed
	return settings


func _generate(map: MapData, settings: GenerationSettings) -> GenerationResult:
	return MapGenerator.generate(map.grid, settings, _biomes, _terrains)


func _layer_id(map: MapData, index: int) -> int:
	return map.get_layers()[index].id


func _codes(map: MapData, index: int) -> PackedInt32Array:
	return map.get_layers()[index].get_codes()


func _snapshot(map: MapData) -> Array:
	return [_codes(map, 0), _codes(map, 1), _codes(map, 2), map.generation.duplicate(true), map.map_seed]


func _hex(col: int, row: int) -> Vector2i:
	return HexCoordinates.even_r_to_axial(Vector2i(col, row))


## Returns the code a terrain gets in a generated layer at (col, row), or a terrain the
## generator didn't put there, so a manual edit is a real change.
func _different_terrain(codes: PackedInt32Array, map: MapData, col: int, row: int) -> StringName:
	var current: int = codes[map.grid.index_of(_hex(col, row))]
	var id: StringName = MapCell.decode(current).terrain_id if current != MapCell.EMPTY else &""
	return &"snow" if id != &"snow" else &"desert"


func test_replace_writes_every_target_layer_and_records_settings() -> void:
	var map := _new_map()
	map.set_cell(_layer_id(map, 2), _hex(3, 3), MapCell.new(&"forest"))
	var settings := _settings(1234)
	var result := _generate(map, settings)
	var command := GenerateCommand.create(map, result, settings, GenerateCommand.Mode.REPLACE)
	assert_false(command.is_empty())
	command.do()
	assert_eq(_codes(map, 0), result.base)
	assert_eq(_codes(map, 1), result.details)
	assert_eq(_codes(map, 2), result.objects, "manual forest replaced")
	assert_eq(map.map_seed, 1234)
	assert_eq(map.generation, settings.to_dict())
	assert_eq(command.get_description(), "Generate map")
	assert_true(command.skipped_layers.is_empty())


func test_undo_redo_restores_exact_state() -> void:
	var map := _new_map()
	map.set_cell(_layer_id(map, 1), _hex(1, 1), MapCell.new(&"river"))
	var before: Array = _snapshot(map)
	var stack := UndoStack.new()
	var settings := _settings(5)
	assert_true(stack.execute(GenerateCommand.create(map, _generate(map, settings), settings, GenerateCommand.Mode.REPLACE)))
	var after: Array = _snapshot(map)
	assert_ne(after, before)
	assert_true(stack.undo())
	assert_eq(_snapshot(map), before, "undo restores cells, settings and seed")
	assert_true(stack.redo())
	assert_eq(_snapshot(map), after)
	assert_eq(stack.undo_description(), "Generate map")


func test_reapplying_the_same_generation_is_empty() -> void:
	var map := _new_map()
	var settings := _settings(9)
	var result := _generate(map, settings)
	GenerateCommand.create(map, result, settings, GenerateCommand.Mode.REPLACE).do()
	assert_true(GenerateCommand.create(map, result, settings, GenerateCommand.Mode.REPLACE).is_empty())


func test_keep_edits_on_never_generated_map() -> void:
	var map := _new_map()
	var settings := _settings(77)
	var result := _generate(map, settings)
	var water_hex: Vector2i = _hex(2, 2)
	var forest_hex: Vector2i = _hex(10, 5)
	map.set_cell(_layer_id(map, 0), water_hex, MapCell.new(&"water", 1))
	map.set_cell(_layer_id(map, 2), forest_hex, MapCell.new(&"forest"))
	var command := GenerateCommand.create(map, result, settings, GenerateCommand.Mode.KEEP_EDITS, null)
	command.do()
	assert_eq(map.get_cell(_layer_id(map, 0), water_hex).terrain_id, &"water", "hand-painted base kept")
	assert_eq(map.get_cell(_layer_id(map, 2), forest_hex).terrain_id, &"forest", "hand-placed forest kept")
	assert_eq(command.kept_hexes, 2)
	var base: PackedInt32Array = _codes(map, 0)
	var objects: PackedInt32Array = _codes(map, 2)
	for i: int in base.size():
		if i != map.grid.index_of(water_hex):
			assert_eq(base[i], result.base[i], "grassland fill replaced at %d" % i)
		if i != map.grid.index_of(forest_hex) and objects[i] != result.objects[i]:
			fail_test("objects differ at %d" % i)
			return
	assert_eq(_codes(map, 1), result.details)


func test_keep_edits_after_previous_generation() -> void:
	var map := _new_map()
	var first_settings := _settings(1)
	var first := _generate(map, first_settings)
	GenerateCommand.create(map, first, first_settings, GenerateCommand.Mode.REPLACE).do()
	# Manual edits on top of the first generation.
	var edited: Array[Vector2i] = [_hex(4, 4), _hex(20, 10), _hex(39, 29)]
	for hex: Vector2i in edited:
		var col_row: Vector2i = HexCoordinates.axial_to_even_r(hex)
		map.set_cell(_layer_id(map, 0), hex, MapCell.new(_different_terrain(first.base, map, col_row.x, col_row.y)))
	var river_hex: Vector2i = _hex(15, 15)
	map.set_cell(_layer_id(map, 1), river_hex, MapCell.new(&"river"))
	var expected_river: bool = first.details[map.grid.index_of(river_hex)] == MapCell.EMPTY
	var base_before: PackedInt32Array = _codes(map, 0)

	var second_settings := _settings(2)
	var second := _generate(map, second_settings)
	var previous := GenerateCommand.previous_result(map, _biomes, _terrains)
	assert_not_null(previous)
	assert_eq(previous.base, first.base, "previous generation reproduced from saved settings")
	GenerateCommand.create(map, second, second_settings, GenerateCommand.Mode.KEEP_EDITS, previous).do()

	var base: PackedInt32Array = _codes(map, 0)
	for i: int in base.size():
		var hex: Vector2i = map.grid.hex_at(i)
		var want: int = base_before[i] if edited.has(hex) else second.base[i]
		if base[i] != want:
			fail_test("base hex %s: got %d, want %d" % [hex, base[i], want])
			return
	if expected_river:
		assert_eq(map.get_cell(_layer_id(map, 1), river_hex).terrain_id, &"river", "manual river kept")
	assert_eq(map.map_seed, 2)
	pass_test("edits kept, the rest regenerated")


func test_previous_result_is_null_for_ungenerated_map() -> void:
	assert_null(GenerateCommand.previous_result(_new_map(), _biomes, _terrains))


func test_locked_and_missing_layers_are_skipped() -> void:
	var map := _new_map()
	map.set_layer_locked(_layer_id(map, 2), true)
	map.remove_layer(_layer_id(map, 1))
	var objects_before: PackedInt32Array = _codes(map, 1)  # Natural objects is now index 1
	var settings := _settings(3)
	var result := _generate(map, settings)
	var command := GenerateCommand.create(map, result, settings, GenerateCommand.Mode.REPLACE)
	command.do()
	assert_eq(command.skipped_layers, ["Terrain details", "Natural objects"] as Array[String])
	assert_eq(_codes(map, 1), objects_before, "locked layer unchanged")
	assert_eq(_codes(map, 0), result.base)


func test_base_falls_back_to_bottom_layer() -> void:
	var map := _new_map()
	map.rename_layer(_layer_id(map, 0), "Ground")
	var ids: Dictionary[GenerateCommand.Target, int] = GenerateCommand.target_layers(map)
	assert_eq(ids[GenerateCommand.Target.BASE], _layer_id(map, 0))
	assert_eq(ids[GenerateCommand.Target.DETAILS], _layer_id(map, 1))
	assert_eq(ids[GenerateCommand.Target.OBJECTS], _layer_id(map, 2))


func test_controller_applies_generation_as_one_step() -> void:
	var map := _new_map()
	var controller := EditorController.new(map, _terrains)
	var settings := _settings(11)
	var command := GenerateCommand.create(map, _generate(map, settings), settings, GenerateCommand.Mode.REPLACE)
	assert_true(controller.apply_generation(command))
	assert_true(controller.undo_stack.can_undo())
	assert_true(controller.undo())
	assert_false(controller.undo_stack.can_undo())
	assert_true(map.generation.is_empty())


func test_generation_survives_save_and_load() -> void:
	var map := _new_map()
	map.terrain_sources = [TerrainRegistry.STARTER_TERRAIN_DIR]
	var settings := _settings(9007199254740993)
	settings.land_ratio = 0.6
	settings.continent_count = 5
	var result := _generate(map, settings)
	GenerateCommand.create(map, result, settings, GenerateCommand.Mode.REPLACE).do()
	var loaded: MapSerializer.LoadResult = MapSerializer.from_json(MapSerializer.to_json(map))
	assert_eq(loaded.error, "")
	var saved := GenerationSettings.new()
	saved.apply_dict(loaded.map.generation)
	assert_eq(saved.to_dict(), settings.to_dict(), "settings saved")
	var again := GenerateCommand.previous_result(loaded.map, _biomes, _terrains)
	assert_eq(again.base, result.base, "same seed + saved settings reproduce the map")
	assert_eq(again.details, result.details)
	assert_eq(again.objects, result.objects)
	assert_eq(loaded.map.get_layers()[0].get_codes(), result.base)
