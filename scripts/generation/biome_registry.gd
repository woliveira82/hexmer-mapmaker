class_name BiomeRegistry
## Ordered set of [BiomeDefinition]s with a precomputed climate lookup table, so assigning a
## biome to each hex is one array read. Ties go to the biome registered first.

const STARTER_BIOME_DIR: String = "res://resources/biomes"
## Lookup table resolution per climate axis.
const TABLE_SIZE: int = 64

var _biomes: Array[BiomeDefinition] = []
var _table := PackedByteArray()


## Adds [param biome]. Returns false if its ID is empty or already registered.
func register(biome: BiomeDefinition) -> bool:
	if biome == null or biome.id.is_empty() or get_biome(biome.id) != null:
		return false
	_biomes.append(biome)
	_table.clear()
	return true


## Returns the biomes in registration order.
func biomes() -> Array[BiomeDefinition]:
	return _biomes.duplicate()


## Returns the biome with [param id], or null.
func get_biome(id: StringName) -> BiomeDefinition:
	for biome: BiomeDefinition in _biomes:
		if biome.id == id:
			return biome
	return null


## Returns the number of biomes.
func size() -> int:
	return _biomes.size()


## Returns the index of the best-matching biome for the climate (both 0–1), or -1 if
## there are no biomes.
func lookup_index(temperature: float, moisture: float) -> int:
	if _biomes.is_empty():
		return -1
	if _table.is_empty():
		_build_table()
	var t: int = clampi(int(temperature * TABLE_SIZE), 0, TABLE_SIZE - 1)
	var m: int = clampi(int(moisture * TABLE_SIZE), 0, TABLE_SIZE - 1)
	return _table[t * TABLE_SIZE + m]


## Returns the best-matching biome for the climate, or null.
func lookup(temperature: float, moisture: float) -> BiomeDefinition:
	var index: int = lookup_index(temperature, moisture)
	return _biomes[index] if index >= 0 else null


## Loads every BiomeDefinition .tres in [param dir_path] (sorted by file name). Returns
## how many were added.
func load_directory(dir_path: String) -> int:
	var files: PackedStringArray = ResourceLoader.list_directory(dir_path)
	files.sort()
	var added: int = 0
	for file: String in files:
		if not file.ends_with(".tres"):
			continue
		var biome := ResourceLoader.load(dir_path.path_join(file)) as BiomeDefinition
		if biome == null or not register(biome):
			push_warning("Skipped biome (not a BiomeDefinition, or empty/duplicate ID): %s" % file)
		else:
			added += 1
	return added


## Returns a registry with the starter biomes.
static func create_starter() -> BiomeRegistry:
	var registry := BiomeRegistry.new()
	registry.load_directory(STARTER_BIOME_DIR)
	return registry


func _build_table() -> void:
	assert(_biomes.size() <= 255, "At most 255 biomes")
	_table.resize(TABLE_SIZE * TABLE_SIZE)
	for t: int in TABLE_SIZE:
		for m: int in TABLE_SIZE:
			var temperature: float = (t + 0.5) / TABLE_SIZE
			var moisture: float = (m + 0.5) / TABLE_SIZE
			var best: int = 0
			var best_distance: float = INF
			for i: int in _biomes.size():
				var distance: float = _biomes[i].climate_distance(temperature, moisture)
				if distance < best_distance:
					best = i
					best_distance = distance
			_table[t * TABLE_SIZE + m] = best
