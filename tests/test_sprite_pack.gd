extends GutTest
## Sprite pack loading (naming convention + optional manifest), applying packs to the
## terrain registry (add / re-skin), and pack paths in the project file.

const ROOT: String = "user://test_sprite_packs"


func before_each() -> void:
	_remove_dir(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT)


func after_all() -> void:
	_remove_dir(ROOT)


func _remove_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	for sub: String in DirAccess.get_directories_at(dir_path):
		_remove_dir(dir_path.path_join(sub))
	for file: String in DirAccess.get_files_at(dir_path):
		DirAccess.remove_absolute(dir_path.path_join(file))
	DirAccess.remove_absolute(dir_path)


## Creates a pack folder with solid-colour sprites: {file_name: Color}, plus an optional manifest.
func _make_pack(folder: String, sprites: Dictionary, manifest: Variant = null) -> String:
	var dir_path: String = ROOT.path_join(folder)
	DirAccess.make_dir_recursive_absolute(dir_path)
	for file_name: String in sprites:
		var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		image.fill(sprites[file_name])
		if file_name.get_extension() == "webp":
			image.save_webp(dir_path.path_join(file_name))
		else:
			image.save_png(dir_path.path_join(file_name))
	if manifest != null:
		var file := FileAccess.open(dir_path.path_join(SpritePack.MANIFEST_FILE), FileAccess.WRITE)
		file.store_string(manifest if manifest is String else JSON.stringify(manifest))
		file.close()
	return dir_path


func _starter_like_registry() -> TerrainRegistry:
	var registry := TerrainRegistry.new()
	var grass := TerrainDefinition.new()
	grass.id = &"grassland"
	grass.display_name = "Grassland"
	grass.category = "Grassland"
	grass.color = Color.GREEN
	registry.register(grass)
	var water := TerrainDefinition.new()
	water.id = &"water"
	water.display_name = "Water"
	water.category = "Water"
	water.color = Color.BLUE
	registry.register(water)
	return registry


## 8-bit sprites quantize colours, so compare with a tolerance.
func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


# --- File names -----------------------------------------------------------------------------

func test_parse_file_name() -> void:
	assert_eq(SpritePack.parse_file_name("grassland_0.png"), ["grassland", 0])
	assert_eq(SpritePack.parse_file_name("pine_forest_12.PNG"), ["pine_forest", 12])
	assert_eq(SpritePack.parse_file_name("volcano.webp"), ["volcano", 0])
	assert_eq(SpritePack.parse_file_name("hills_2b.png"), ["hills_2b", 0])
	assert_eq(SpritePack.parse_file_name("Bad Name.png"), [])
	assert_eq(SpritePack.parse_file_name("1st_0.png"), [])
	assert_eq(SpritePack.parse_file_name("notes.txt"), [])


func test_humanize() -> void:
	assert_eq(SpritePack.humanize("pine_forest"), "Pine Forest")


# --- Loading --------------------------------------------------------------------------------

func test_convention_only_folder() -> void:
	var path: String = _make_pack("plain", {
		"volcano_1.png": Color.RED, "volcano_0.png": Color.ORANGE, "volcano_10.png": Color.BLACK,
		"grassland.webp": Color.GREEN, "readme.txt": Color.WHITE,
	})
	var pack := SpritePack.load_folder(path)
	assert_true(pack.ok(), pack.error)
	assert_eq(pack.name, "plain")
	assert_eq(pack.entries.size(), 2)
	var volcano: SpritePack.Entry = pack.get_entry(&"volcano")
	assert_eq(volcano.files, ["volcano_0.png", "volcano_1.png", "volcano_10.png"] as Array[String],
		"variants ordered by number, not by name")
	assert_eq(volcano.variants.size(), 3)
	assert_eq(volcano.variants[0].get_width(), 8)
	assert_true(_near(volcano.color, Color.ORANGE), "colour from the first sprite")
	assert_eq(volcano.category, "", "category not set by convention")
	assert_eq(pack.get_entry(&"grassland").files, ["grassland.webp"] as Array[String])
	assert_eq(pack.warnings.size(), 0, "non-images are ignored silently: %s" % [pack.warnings])


func test_badly_named_images_are_skipped_with_a_warning() -> void:
	var path: String = _make_pack("bad", {"Big Tree.png": Color.GREEN, "oak_0.png": Color.GREEN})
	var pack := SpritePack.load_folder(path)
	assert_true(pack.ok())
	assert_eq(pack.entries.size(), 1)
	assert_eq(pack.warnings.size(), 1)
	assert_string_contains(pack.warnings[0], "Big Tree.png")


func test_manifest_sets_fields_and_explicit_variants() -> void:
	var path: String = _make_pack("manifest", {
		"lava_a.png": Color.RED, "lava_b.png": Color.YELLOW, "volcano_0.png": Color.GRAY,
		"volcano_1.png": Color.DIM_GRAY,
	}, {
		"name": "Fire pack",
		"terrains": [
			{"id": "lava", "name": "Lava field", "category": "Mountains", "color": "#a03020",
				"variants": ["lava_b.png", "lava_a.png", "missing.png"]},
			{"id": "volcano", "name": "Volcano"},
		],
	})
	var pack := SpritePack.load_folder(path)
	assert_true(pack.ok(), pack.error)
	assert_eq(pack.name, "Fire pack")
	assert_eq(pack.entries.size(), 2, "lava_a/lava_b are claimed by the manifest, not new terrains")
	var lava: SpritePack.Entry = pack.entries[0]
	assert_eq(lava.id, &"lava")
	assert_eq(lava.display_name, "Lava field")
	assert_eq(lava.category, "Mountains")
	assert_true(lava.has_color)
	assert_true(_near(lava.color, Color.html("#a03020")), "manifest colour wins")
	assert_eq(lava.files, ["lava_b.png", "lava_a.png"] as Array[String], "manifest order kept")
	var volcano: SpritePack.Entry = pack.entries[1]
	assert_eq(volcano.files, ["volcano_0.png", "volcano_1.png"] as Array[String],
		"no variants list: files by convention")
	assert_eq(pack.warnings.size(), 1)
	assert_string_contains(pack.warnings[0], "missing.png")


func test_bad_manifest_entries_are_warnings() -> void:
	var path: String = _make_pack("entries", {"oak_0.png": Color.GREEN}, {"terrains": [
		{"name": "no id"}, {"id": "Bad Id"}, "not an object",
		{"id": "oak", "color": "green-ish", "category": 3},
		{"id": "oak"},
	]})
	var pack := SpritePack.load_folder(path)
	assert_true(pack.ok(), pack.error)
	assert_eq(pack.entries.size(), 1)
	assert_eq(pack.entries[0].category, "")
	assert_false(pack.entries[0].has_color)
	assert_eq(pack.warnings.size(), 6, str(pack.warnings))


func test_broken_manifest_fails_the_pack() -> void:
	var pack := SpritePack.load_folder(_make_pack("broken", {"oak_0.png": Color.GREEN}, "{ not json"))
	assert_false(pack.ok())
	assert_string_contains(pack.error, "JSON error")
	pack = SpritePack.load_folder(_make_pack("wrong", {}, {"terrains": "oak"}))
	assert_false(pack.ok())
	assert_string_contains(pack.error, "\"terrains\" must be a list")


func test_missing_folder_fails() -> void:
	var pack := SpritePack.load_folder(ROOT.path_join("nowhere"))
	assert_false(pack.ok())
	assert_string_contains(pack.error, "not found")


func test_empty_folder_warns() -> void:
	var pack := SpritePack.load_folder(_make_pack("empty", {}))
	assert_true(pack.ok())
	assert_eq(pack.entries.size(), 0)
	assert_eq(pack.warnings.size(), 1)


func test_unreadable_image_is_skipped() -> void:
	var path: String = _make_pack("corrupt", {"oak_0.png": Color.GREEN})
	var file := FileAccess.open(path.path_join("oak_1.png"), FileAccess.WRITE)
	file.store_string("not a png")
	file.close()
	var pack := SpritePack.load_folder(path)
	# Godot logs several engine errors for the corrupt file; they are expected here.
	var errors: Array = get_errors()
	assert_gt(errors.size(), 0, "Godot reports the unreadable file")
	for e: Variant in errors:
		e.handled = true
	assert_eq(pack.get_entry(&"oak").files, ["oak_0.png"] as Array[String])
	assert_eq(pack.warnings.size(), 1)
	assert_string_contains(pack.warnings[0], "oak_1.png")


func test_average_color_ignores_transparent_pixels() -> void:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.fill_rect(Rect2i(0, 0, 2, 4), Color.RED)
	assert_true(SpritePack.average_color(image).is_equal_approx(Color.RED))


# --- Applying to the registry --------------------------------------------------------------

func test_apply_adds_new_terrains() -> void:
	var registry := _starter_like_registry()
	var pack := SpritePack.load_folder(_make_pack("add", {"pine_forest_0.png": Color.DARK_GREEN}))
	var changes := registry.apply_pack(pack)
	assert_eq(changes.added, [&"pine_forest"] as Array[StringName])
	assert_eq(changes.reskinned.size(), 0)
	var definition: TerrainDefinition = registry.get_definition(&"pine_forest")
	assert_eq(definition.display_name, "Pine Forest")
	assert_eq(definition.category, SpritePack.DEFAULT_CATEGORY)
	assert_eq(definition.variants.size(), 1)
	assert_true(_near(definition.color, Color.DARK_GREEN))
	assert_eq(registry.ids().back(), &"pine_forest", "new terrains go to the end of the palette")


func test_apply_reskins_existing_terrains_keeping_unset_fields() -> void:
	var registry := _starter_like_registry()
	var original: TerrainDefinition = registry.get_definition(&"grassland")
	var pack := SpritePack.load_folder(_make_pack("reskin", {
		"grassland_0.png": Color.YELLOW, "grassland_1.png": Color.YELLOW,
	}))
	var changes := registry.apply_pack(pack)
	assert_eq(changes.reskinned, [&"grassland"] as Array[StringName])
	var definition: TerrainDefinition = registry.get_definition(&"grassland")
	assert_eq(definition.variants.size(), 2)
	assert_eq(definition.display_name, "Grassland", "name kept")
	assert_eq(definition.category, "Grassland", "category kept")
	assert_eq(definition.color, Color.GREEN, "placeholder colour kept without a manifest colour")
	assert_eq(registry.ids(), [&"grassland", &"water"] as Array[StringName], "palette order kept")
	assert_eq(original.variants.size(), 0, "the original definition is not modified")


func test_manifest_only_entry_renames_without_changing_sprites() -> void:
	var registry := _starter_like_registry()
	registry.get_definition(&"water").variants = [ImageTexture.create_from_image(
		Image.create(2, 2, false, Image.FORMAT_RGBA8))] as Array[Texture2D]
	var pack := SpritePack.load_folder(_make_pack("rename", {}, {"terrains": [
		{"id": "water", "name": "Sea", "category": "Ocean", "color": "#0000ff"},
		{"id": "nothing"},
	]}))
	var changes := registry.apply_pack(pack)
	assert_eq(changes.reskinned, [&"water"] as Array[StringName])
	assert_eq(changes.added.size(), 0, "a new terrain with no sprites or colour is skipped")
	var water: TerrainDefinition = registry.get_definition(&"water")
	assert_eq(water.display_name, "Sea")
	assert_eq(water.category, "Ocean")
	assert_eq(water.variants.size(), 1, "sprites kept")
	assert_false(registry.has(&"nothing"))
	assert_string_contains(pack.warnings.back(), "nothing")


func test_later_packs_win() -> void:
	var registry := _starter_like_registry()
	registry.apply_pack(SpritePack.load_folder(_make_pack("first", {"grassland_0.png": Color.RED})))
	registry.apply_pack(SpritePack.load_folder(_make_pack("second", {
		"grassland_0.png": Color.BLUE, "grassland_1.png": Color.BLUE})))
	assert_eq(registry.get_definition(&"grassland").variants.size(), 2)


func test_failed_pack_changes_nothing() -> void:
	var registry := _starter_like_registry()
	var changes := registry.apply_pack(SpritePack.load_folder(ROOT.path_join("nowhere")))
	assert_eq(changes.added.size() + changes.reskinned.size(), 0)
	assert_eq(registry.ids().size(), 2)


# --- Paths and the project file ------------------------------------------------------------

func test_relative_and_resolved_paths() -> void:
	assert_eq(SpritePack.relative_path("C:/maps/packs/forest", "C:/maps"), "packs/forest")
	assert_eq(SpritePack.relative_path("C:/art/forest", "C:/maps/world"), "../../art/forest")
	assert_eq(SpritePack.relative_path("D:/art/forest", "C:/maps"), "D:/art/forest", "other drive")
	assert_eq(SpritePack.relative_path("/home/a/packs", "/home/a/maps"), "../packs")
	assert_eq(SpritePack.relative_path("C:\\maps\\packs", "C:/maps"), "packs")
	assert_eq(SpritePack.resolve_path("../packs", "/home/a/maps"), "/home/a/packs")
	assert_eq(SpritePack.resolve_path("packs/forest", "C:/maps"), "C:/maps/packs/forest")
	assert_eq(SpritePack.resolve_path("D:/art", "C:/maps"), "D:/art", "absolute kept")
	for target: String in ["C:/maps/packs/x", "C:/other/y", "/home/a/b/c"]:
		var base: String = "C:/maps/world" if target.begins_with("C:") else "/home/a/maps"
		assert_eq(SpritePack.resolve_path(SpritePack.relative_path(target, base), base), target,
			"round trip %s" % target)


func test_project_file_round_trips_pack_paths() -> void:
	var map := MapData.create_default(HexGrid.new(2, 2), HexLayout.new())
	map.sprite_packs = ["C:/maps/packs/forest", "D:/art/fire"] as Array[String]
	var data: Dictionary = MapSerializer.to_dict(map, {}, "C:/maps")
	assert_gte(data["format_version"], 3, "sprite packs need format 3 or later")
	assert_eq(data["sprite_packs"], ["packs/forest", "D:/art/fire"] as Array[String])
	var loaded := MapSerializer.from_json(JSON.stringify(data), "C:/maps")
	assert_true(loaded.ok(), loaded.error)
	assert_eq(loaded.map.sprite_packs, map.sprite_packs)


func test_save_file_writes_paths_relative_to_the_project() -> void:
	var map := MapData.create_default(HexGrid.new(2, 2), HexLayout.new())
	var pack_dir: String = ProjectSettings.globalize_path(_make_pack("near", {"oak_0.png": Color.GREEN}))
	var project: String = ProjectSettings.globalize_path(ROOT.path_join("world.hexmer"))
	map.sprite_packs = [pack_dir] as Array[String]
	assert_eq(MapSerializer.save_file(project, map), "")
	var text: String = FileAccess.get_file_as_string(project)
	assert_eq(JSON.parse_string(text)["sprite_packs"], ["near"])
	var loaded := MapSerializer.load_file(project)
	assert_eq(loaded.map.sprite_packs, [pack_dir] as Array[String])


func test_older_files_and_bad_pack_lists() -> void:
	var map := MapData.create_default(HexGrid.new(2, 2), HexLayout.new())
	var data: Dictionary = MapSerializer.to_dict(map)
	data.erase("sprite_packs")
	data["format_version"] = 2
	var loaded := MapSerializer.from_json(JSON.stringify(data))
	assert_true(loaded.ok(), loaded.error)
	assert_eq(loaded.map.sprite_packs.size(), 0)
	data["sprite_packs"] = "packs"
	assert_false(MapSerializer.from_json(JSON.stringify(data)).ok())
	data["sprite_packs"] = [""]
	assert_string_contains(MapSerializer.from_json(JSON.stringify(data)).error, "sprite_packs")
