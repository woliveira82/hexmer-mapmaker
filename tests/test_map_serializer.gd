extends GutTest
## MapSerializer: JSON round trips, the cell row encoding, file I/O and invalid files.

const TEST_PATH: String = "user://test_map_serializer.hexmer"


func after_each() -> void:
	for path: String in [TEST_PATH, TEST_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


## Builds a small map with content on several layers, a reordered/renamed/hidden/locked
## layer, a removed layer (so IDs have a gap), metadata and a large seed.
func _make_map(orientation: HexLayout.HexOrientation) -> MapData:
	var map := MapData.create_default(HexGrid.new(7, 5), HexLayout.new(orientation, Vector2(24.0, 20.0)))
	var layers: Array[MapLayer] = map.get_layers()
	map.fill_layer(layers[0].id, MapCell.new(&"grassland", 1))
	for col: int in 7:
		map.set_cell(layers[0].id, HexCoordinates.even_r_to_axial(Vector2i(col, 2)), MapCell.new(&"water", col % 2))
	map.set_cell(layers[2].id, HexCoordinates.even_r_to_axial(Vector2i(3, 1)), MapCell.new(&"forest", 1))
	map.set_cell(layers[2].id, HexCoordinates.even_r_to_axial(Vector2i(6, 4)), MapCell.new(&"forest", 0))
	map.set_cell(layers[5].id, HexCoordinates.even_r_to_axial(Vector2i(0, 0)), MapCell.new(&"snow", 3))
	map.remove_layer(layers[3].id)
	map.rename_layer(layers[2].id, "Trees")
	map.move_layer(layers[2].id, 4)
	map.set_layer_visible(layers[1].id, false)
	map.set_layer_locked(layers[4].id, true)
	map.map_seed = 9007199254740993  # 2^53 + 1: not representable as a JSON number
	map.metadata = {"name": "Test map", "tags": ["a", "b"]}
	map.generation = {"seed": "9007199254740993", "land_ratio": 0.45, "continent_count": 3}
	map.terrain_sources = [TerrainRegistry.STARTER_TERRAIN_DIR]
	map.set_annotation(layers[5].id, HexCoordinates.even_r_to_axial(Vector2i(2, 3)),
		MapAnnotation.new("Old \"Mill\" — ñ", MapAnnotation.Marker.STAR, Color(1.0, 0.8, 0.0, 0.5), 1.5))
	map.set_annotation(layers[5].id, HexCoordinates.even_r_to_axial(Vector2i(6, 0)), MapAnnotation.new("Capital"))
	map.set_annotation(layers[0].id, HexCoordinates.even_r_to_axial(Vector2i(0, 4)),
		MapAnnotation.new("", MapAnnotation.Marker.CROSS, Color.RED, 0.25))
	return map


## Returns a comparable description of the whole map.
func _describe(map: MapData) -> Dictionary:
	var layers: Array = []
	for layer: MapLayer in map.get_layers():
		var cells: Dictionary = {}
		for hex: Vector2i in layer.used_hexes():
			var cell: MapCell = layer.get_cell(hex)
			cells[hex] = "%s:%d" % [cell.terrain_id, cell.variant]
		var annotations: Dictionary = {}
		var by_hex: Dictionary[Vector2i, MapAnnotation] = layer.get_annotations()
		for hex: Vector2i in by_hex:
			var a: MapAnnotation = by_hex[hex]
			annotations[hex] = [a.text, a.marker, a.color.to_html(true), a.size]
		layers.append([layer.id, layer.name, layer.visible, layer.locked, layer.cell_count(), cells, annotations])
	return {
		"size": Vector2i(map.grid.width, map.grid.height),
		"orientation": map.layout.orientation,
		"hex_size": map.layout.hex_size,
		"seed": map.map_seed,
		"metadata": map.metadata,
		"generation": map.generation,
		"sources": map.terrain_sources,
		"layers": layers,
	}


func _load_dict(data: Dictionary) -> MapSerializer.LoadResult:
	return MapSerializer.from_json(JSON.stringify(data))


func _assert_fails(data: Variant, expected_fragment: String) -> void:
	var result: MapSerializer.LoadResult
	if data is String:
		result = MapSerializer.from_json(data)
	else:
		result = _load_dict(data)
	assert_false(result.ok(), "should fail: %s" % expected_fragment)
	assert_null(result.map)
	assert_string_contains(result.error, expected_fragment)


# --- Round trips ----------------------------------------------------------------------------

func test_round_trip_pointy_top() -> void:
	var map := _make_map(HexLayout.HexOrientation.POINTY_TOP)
	var result := MapSerializer.from_json(MapSerializer.to_json(map, {"zoom": 2.5}))
	assert_true(result.ok(), result.error)
	assert_eq(_describe(result.map), _describe(map))
	assert_eq(result.editor_state, {"zoom": 2.5})


func test_round_trip_flat_top() -> void:
	var map := _make_map(HexLayout.HexOrientation.FLAT_TOP)
	var result := MapSerializer.from_json(MapSerializer.to_json(map))
	assert_true(result.ok(), result.error)
	assert_eq(_describe(result.map), _describe(map))
	assert_eq(result.map.layout.orientation, HexLayout.HexOrientation.FLAT_TOP)


func test_loaded_map_picks_hexes_like_the_original() -> void:
	var map := _make_map(HexLayout.HexOrientation.FLAT_TOP)
	var loaded: MapData = MapSerializer.from_json(MapSerializer.to_json(map)).map
	for hex: Vector2i in map.grid.cells():
		var center: Vector2 = map.layout.hex_to_pixel(hex)
		assert_eq(loaded.layout.hex_to_pixel(hex), center)
		assert_eq(loaded.layout.pixel_to_hex(center), hex)


func test_new_layers_after_load_get_fresh_ids() -> void:
	var map := _make_map(HexLayout.HexOrientation.POINTY_TOP)
	var loaded: MapData = MapSerializer.from_json(MapSerializer.to_json(map)).map
	var used: Array[int] = []
	for layer: MapLayer in loaded.get_layers():
		used.append(layer.id)
	assert_false(used.has(loaded.add_layer("New").id))


func test_unknown_terrain_ids_are_kept() -> void:
	var map := MapData.new(HexGrid.new(3, 2), HexLayout.new())
	var layer := map.add_layer("Base")
	map.set_cell(layer.id, Vector2i(1, 0), MapCell.new(&"pack_that_is_gone", 7))
	var result := MapSerializer.from_json(MapSerializer.to_json(map))
	assert_eq(result.terrain_ids, ["pack_that_is_gone"] as Array[String], "file terrain table exposed")
	var loaded: MapData = result.map
	var cell: MapCell = loaded.get_cell(loaded.get_layers()[0].id, Vector2i(1, 0))
	assert_eq(cell.terrain_id, &"pack_that_is_gone")
	assert_eq(cell.variant, 7)


func test_output_is_deterministic() -> void:
	var map := _make_map(HexLayout.HexOrientation.POINTY_TOP)
	var text: String = MapSerializer.to_json(map)
	assert_eq(MapSerializer.to_json(map), text)
	var reloaded: MapData = MapSerializer.from_json(text).map
	assert_eq(MapSerializer.to_json(reloaded), text, "save → load → save gives identical text")


# --- Encoding -------------------------------------------------------------------------------

func test_rows_are_run_length_encoded() -> void:
	var map := MapData.new(HexGrid.new(4, 2), HexLayout.new())
	var layer := map.add_layer("Base")
	map.add_layer("Empty")
	map.set_cell(layer.id, HexCoordinates.even_r_to_axial(Vector2i(0, 0)), MapCell.new(&"water"))
	map.set_cell(layer.id, HexCoordinates.even_r_to_axial(Vector2i(1, 0)), MapCell.new(&"water"))
	map.set_cell(layer.id, HexCoordinates.even_r_to_axial(Vector2i(3, 0)), MapCell.new(&"forest", 2))
	map.set_cell(layer.id, HexCoordinates.even_r_to_axial(Vector2i(3, 1)), MapCell.new(&"water", 1))
	var data: Dictionary = MapSerializer.to_dict(map)
	assert_eq(data["format_version"], MapSerializer.FORMAT_VERSION)
	assert_eq(data["terrains"], ["water", "forest"], "terrains numbered in order of first use")
	assert_eq(data["layers"][0]["rows"], ["2:1:0 1:0:0 1:2:2", "3:0:0 1:1:1"])
	assert_eq(data["layers"][1]["rows"], ["4:0:0", "4:0:0"])
	assert_eq(data["map"]["seed"], "0", "seed saved as a string")


func test_hand_written_file_loads() -> void:
	var text := """{
		"format_version": 1,
		"map": {"width": 3, "height": 2, "orientation": "pointy_top", "hex_size": [16, 16], "seed": 42},
		"terrains": ["desert"],
		"layers": [{"id": 5, "name": "Ground", "rows": ["3:1:0", "1:0:0  2:1:1"]}]
	}"""
	var result := MapSerializer.from_json(text)
	assert_true(result.ok(), result.error)
	var map: MapData = result.map
	assert_eq(map.map_seed, 42, "numeric seeds are accepted")
	assert_eq(map.layout.hex_size, Vector2(16, 16))
	var layer: MapLayer = map.get_layer(5)
	assert_true(layer.visible, "visible defaults to true")
	assert_false(layer.locked, "locked defaults to false")
	assert_eq(layer.cell_count(), 5)
	assert_null(layer.get_cell(HexCoordinates.even_r_to_axial(Vector2i(0, 1))))
	assert_eq(layer.get_cell(HexCoordinates.even_r_to_axial(Vector2i(2, 1))).variant, 1)
	assert_eq(result.editor_state, {})


# --- Files ----------------------------------------------------------------------------------

func test_file_round_trip_and_overwrite() -> void:
	var map := _make_map(HexLayout.HexOrientation.POINTY_TOP)
	assert_eq(MapSerializer.save_file(TEST_PATH, MapData.new(HexGrid.new(1, 1), HexLayout.new())), "")
	assert_eq(MapSerializer.save_file(TEST_PATH, map, {"zoom": 1.0}), "", "overwrites an existing file")
	assert_false(FileAccess.file_exists(TEST_PATH + ".tmp"), "temporary file removed")
	var result := MapSerializer.load_file(TEST_PATH)
	assert_true(result.ok(), result.error)
	assert_eq(_describe(result.map), _describe(map))


func test_missing_file_reports_an_error() -> void:
	var result := MapSerializer.load_file("user://does_not_exist.hexmer")
	assert_false(result.ok())
	assert_string_contains(result.error, "not found")


func test_unwritable_path_reports_an_error() -> void:
	var map := MapData.new(HexGrid.new(1, 1), HexLayout.new())
	assert_ne(MapSerializer.save_file("user://no_such_dir/x/map.hexmer", map), "")


# --- Invalid files --------------------------------------------------------------------------

func _valid() -> Dictionary:
	return {
		"format_version": 1,
		"map": {"width": 2, "height": 1, "orientation": "pointy_top", "hex_size": [32, 32], "seed": "1"},
		"terrains": ["water"],
		"layers": [{"id": 1, "name": "Base", "visible": true, "locked": false, "rows": ["2:1:0"]}],
	}


func test_valid_fixture_loads() -> void:
	var result := _load_dict(_valid())
	assert_true(result.ok(), result.error)


func test_rejects_non_map_files() -> void:
	_assert_fails("not json at all", "JSON error")
	_assert_fails("[1, 2, 3]", "expected a JSON object")
	_assert_fails("{}", "format_version")


func test_rejects_unsupported_versions() -> void:
	var data := _valid()
	data["format_version"] = 99
	_assert_fails(data, "newer version")
	data["format_version"] = 0
	_assert_fails(data, "format_version")
	data["format_version"] = "1"
	_assert_fails(data, "format_version")


func test_rejects_bad_map_settings() -> void:
	var cases: Array = [
		["width", 0, "width"],
		["width", 1.5, "width"],
		["height", MapSerializer.MAX_DIMENSION + 1, "height"],
		["orientation", "sideways", "orientation"],
		["hex_size", [32], "hex_size"],
		["hex_size", [32, -1], "hex_size"],
		["seed", "abc", "seed"],
	]
	for case: Array in cases:
		var data := _valid()
		data["map"][case[0]] = case[1]
		_assert_fails(data, case[2])
	var missing := _valid()
	missing.erase("map")
	_assert_fails(missing, "\"map\"")


func test_generation_settings_round_trip() -> void:
	var data := _valid()
	var version_1 := _load_dict(data)
	assert_true(version_1.ok(), version_1.error)
	assert_eq(version_1.map.generation, {}, "format 1 files have no generation settings")
	var settings := {"seed": "18446744073709", "land_ratio": 0.6, "continent_count": 4}
	data["format_version"] = MapSerializer.FORMAT_VERSION
	data["generation"] = settings
	var loaded := _load_dict(data)
	assert_true(loaded.ok(), loaded.error)
	assert_eq(loaded.map.generation, settings)
	assert_eq(MapSerializer.to_dict(loaded.map)["generation"], settings, "written back unchanged")
	data["generation"] = [1, 2]
	_assert_fails(data, "\"generation\"")


func test_rejects_bad_terrain_lists() -> void:
	var data := _valid()
	data["terrains"] = ["water", "water"]
	_assert_fails(data, "duplicate")
	data["terrains"] = ["water", 3]
	_assert_fails(data, "terrains")
	data.erase("terrains")
	_assert_fails(data, "terrains")


func test_rejects_bad_layers() -> void:
	var cases: Array = [
		[[], "non-empty"],
		[["oops"], "must be an object"],
		[[{"id": 0, "name": "A", "rows": ["2:1:0"]}], "\"id\""],
		[[{"id": 1, "rows": ["2:1:0"]}], "\"name\""],
		[[{"id": 1, "name": "A", "visible": "yes", "rows": ["2:1:0"]}], "\"visible\""],
		[[{"id": 1, "name": "A", "rows": ["2:1:0"]}, {"id": 1, "name": "B", "rows": ["2:0:0"]}],
			"duplicate layer id"],
		[[{"id": 1, "name": "A", "rows": []}], "\"rows\""],
		[[{"id": 1, "name": "A", "rows": [5]}], "expected a string"],
		[[{"id": 1, "name": "A", "rows": ["1:1:0"]}], "add up"],
		[[{"id": 1, "name": "A", "rows": ["3:1:0"]}], "add up"],
		[[{"id": 1, "name": "A", "rows": ["2:2:0"]}], "not in \"terrains\""],
		[[{"id": 1, "name": "A", "rows": ["2:1:-1"]}], "variant"],
		[[{"id": 1, "name": "A", "rows": ["2x1"]}], "bad cell run"],
	]
	for case: Array in cases:
		var data := _valid()
		data["layers"] = case[0]
		_assert_fails(data, case[1])


# --- Annotations ----------------------------------------------------------------------------

func test_annotations_are_written_per_layer_in_row_order() -> void:
	var map := _make_map(HexLayout.HexOrientation.POINTY_TOP)
	var data: Dictionary = MapSerializer.to_dict(map)
	var with_annotations: Array = []
	for entry: Dictionary in data["layers"]:
		if entry.has("annotations"):
			with_annotations.append(entry)
	assert_eq(with_annotations.size(), 2, "only layers with annotations get the list")
	var annotations: Array = map.get_layers().filter(func(l: MapLayer) -> bool: return l.annotation_count() == 2)
	assert_eq(annotations.size(), 1)
	for entry: Dictionary in with_annotations:
		if entry["annotations"].size() == 2:
			assert_eq(entry["annotations"][0]["text"], "Capital", "row 0 comes before row 3")
			assert_eq(entry["annotations"][1]["marker"], "star")
			assert_eq(entry["annotations"][1]["color"], "#ffcc0080")


func test_format_3_files_load_without_annotations() -> void:
	var data := _valid()
	data["format_version"] = 3
	var result := _load_dict(data)
	assert_true(result.ok(), result.error)
	assert_eq(result.map.get_layers()[0].annotation_count(), 0)


func test_annotation_defaults() -> void:
	var data := _valid()
	data["format_version"] = MapSerializer.FORMAT_VERSION
	data["layers"][0]["annotations"] = [{"q": 1, "r": 0, "text": "Ford"}]
	var result := _load_dict(data)
	assert_true(result.ok(), result.error)
	var annotation: MapAnnotation = result.map.get_annotation(1, Vector2i(1, 0))
	assert_eq(annotation.text, "Ford")
	assert_eq(annotation.marker, MapAnnotation.Marker.NONE)
	assert_eq(annotation.color, MapAnnotation.DEFAULT_COLOR)
	assert_eq(annotation.size, MapAnnotation.DEFAULT_SIZE)


func test_rejects_bad_annotations() -> void:
	var cases: Array = [
		["nope", "\"annotations\" must be a list"],
		[[5], "must be an object"],
		[[{"q": 5, "r": 0, "text": "A"}], "axial coordinates"],
		[[{"q": 0, "text": "A"}], "axial coordinates"],
		[[{"q": 0, "r": 0, "text": 3}], "\"text\""],
		[[{"q": 0, "r": 0, "text": "x".repeat(MapAnnotation.MAX_TEXT_LENGTH + 1)}], "\"text\""],
		[[{"q": 0, "r": 0, "text": "A", "marker": "moon"}], "\"marker\""],
		[[{"q": 0, "r": 0, "text": "A", "color": "nope"}], "\"color\""],
		[[{"q": 0, "r": 0, "text": "A", "size": 10}], "\"size\""],
		[[{"q": 0, "r": 0, "text": "A", "size": "big"}], "\"size\""],
		[[{"q": 0, "r": 0, "text": "  "}], "no text and no marker"],
		[[{"q": 0, "r": 0, "text": "A"}, {"q": 0, "r": 0, "text": "B"}], "already has an annotation"],
	]
	for case: Array in cases:
		var data := _valid()
		data["layers"][0]["annotations"] = case[0]
		_assert_fails(data, case[1])


# --- Offset type (format 5) -----------------------------------------------------------------

func _flat_map(type: HexCoordinates.OffsetType) -> MapData:
	var map := MapData.create_default(HexGrid.new(6, 5, type), HexLayout.new(HexLayout.HexOrientation.FLAT_TOP, Vector2(10, 10)))
	var id: int = map.get_layers()[0].id
	for col: int in 6:
		map.set_cell(id, map.grid.to_axial(Vector2i(col, col % 5)), MapCell.new(&"water", col))
	map.set_annotation(id, map.grid.to_axial(Vector2i(5, 0)), MapAnnotation.new("Corner"))
	return map


func test_offset_type_round_trips() -> void:
	for type: HexCoordinates.OffsetType in HexCoordinates.OffsetType.values():
		var map := _flat_map(type)
		var loaded: MapSerializer.LoadResult = MapSerializer.from_json(MapSerializer.to_json(map))
		assert_eq(loaded.error, "")
		assert_eq(loaded.map.grid.offset_type, type)
		var layer: MapLayer = loaded.map.get_layers()[0]
		assert_eq(layer.used_hexes(), map.get_layers()[0].used_hexes(), "same hexes")
		assert_eq(layer.get_annotation(map.grid.to_axial(Vector2i(5, 0))).text, "Corner")


func test_older_flat_top_files_keep_their_hexes() -> void:
	var map := _flat_map(HexCoordinates.OffsetType.EVEN_R)
	var data: Dictionary = MapSerializer.to_dict(map)
	data["format_version"] = 4
	data["map"].erase("offset")
	var loaded: MapSerializer.LoadResult = MapSerializer.from_dict(data)
	assert_eq(loaded.error, "")
	assert_eq(loaded.map.grid.offset_type, HexCoordinates.OffsetType.EVEN_R)
	assert_eq(loaded.map.get_layers()[0].used_hexes(), map.get_layers()[0].used_hexes(), "nothing moves")


func test_bad_offset_types_are_refused() -> void:
	var data: Dictionary = MapSerializer.to_dict(_flat_map(HexCoordinates.OffsetType.EVEN_Q))
	data["map"]["orientation"] = "pointy_top"
	_assert_fails(data, "map.offset")
	data["map"]["offset"] = "odd_r"
	_assert_fails(data, "map.offset")
