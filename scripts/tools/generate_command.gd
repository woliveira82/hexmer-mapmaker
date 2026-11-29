class_name GenerateCommand
extends EditCommand
## Applies a [GenerationResult] to a map as one undo step: base terrain, terrain details
## (rivers) and natural objects (forests) go to the layers named in [constant TARGET_LAYER_NAMES],
## and the generation settings and seed are recorded on the map ([member MapData.generation]).
##
## [enum Mode] REPLACE overwrites the target layers completely. KEEP_EDITS leaves manual edits
## alone: a hex is a manual edit when its terrain differs from what the previous generation
## put there (regenerated from the map's saved settings, see [method previous_result]). On a
## map that was never generated, the base layer's most common terrain counts as background
## fill and everything else, on every target layer, is kept. Variants are ignored when
## comparing, so a changed sprite count doesn't turn every hex into an "edit".
## Locked target layers are left unchanged and listed in [member skipped_layers].

enum Mode { REPLACE, KEEP_EDITS }
enum Target { BASE, DETAILS, OBJECTS }

## Layer each part of the result goes to, by name. The base terrain falls back to the bottom
## layer when no layer has that name; the others are skipped.
const TARGET_LAYER_NAMES: Dictionary[Target, String] = {
	Target.BASE: "Base terrain",
	Target.DETAILS: "Terrain details",
	Target.OBJECTS: "Natural objects",
}

var map: MapData
## Names of target layers left unchanged because they are locked or don't exist.
var skipped_layers: Array[String] = []
## Number of hexes kept as manual edits (KEEP_EDITS only).
var kept_hexes: int = 0

var _cell_commands: Array[SetCellsCommand] = []
## Layer ID → its codes after the command, for the target layers it writes.
var _layer_after: Dictionary[int, PackedInt32Array] = {}
var _before_generation: Dictionary
var _after_generation: Dictionary
var _before_seed: int
var _after_seed: int


func _init(p_map: MapData) -> void:
	map = p_map


## Builds the command that applies [param result] (generated with [param settings] for this
## map's grid) in [param mode]. [param previous] is the result of the map's last generation
## (see [method previous_result]), or null; only KEEP_EDITS uses it.
static func create(
	p_map: MapData, result: GenerationResult, settings: GenerationSettings, mode: Mode,
	previous: GenerationResult = null
) -> GenerateCommand:
	assert(result.width == p_map.grid.width and result.height == p_map.grid.height, "result must match the map")
	var command := GenerateCommand.new(p_map)
	command._before_generation = p_map.generation.duplicate(true)
	command._after_generation = settings.to_dict()
	command._before_seed = p_map.map_seed
	command._after_seed = settings.map_seed
	if previous != null and (previous.width != result.width or previous.height != result.height):
		previous = null
	var layer_ids: Dictionary[Target, int] = target_layers(p_map)
	var generated: Dictionary[Target, PackedInt32Array] = {
		Target.BASE: result.base, Target.DETAILS: result.details, Target.OBJECTS: result.objects,
	}
	for target: Target in TARGET_LAYER_NAMES:
		var layer: MapLayer = p_map.get_layer(layer_ids[target])
		if layer == null or layer.locked:
			command.skipped_layers.append(TARGET_LAYER_NAMES[target] if layer == null else layer.name)
			continue
		var baseline := PackedInt32Array()
		if mode == Mode.KEEP_EDITS:
			baseline = _baseline(layer, target, previous)
		command._add_layer_changes(layer, generated[target], baseline)
	return command


## Returns the layer ID for each [enum Target] (-1 when there is no such layer).
static func target_layers(p_map: MapData) -> Dictionary[Target, int]:
	var ids: Dictionary[Target, int] = {}
	for target: Target in TARGET_LAYER_NAMES:
		ids[target] = -1
		for layer: MapLayer in p_map.get_layers():
			if layer.name == TARGET_LAYER_NAMES[target]:
				ids[target] = layer.id
				break
	if ids[Target.BASE] < 0 and p_map.layer_count() > 0:
		ids[Target.BASE] = p_map.get_layers()[0].id
	return ids


## Regenerates what the map's last generation produced, from its saved settings, or returns
## null if the map was never generated. Generation is deterministic, so this matches the
## original as long as the generator, biomes and terrain library are unchanged.
static func previous_result(
	p_map: MapData, biomes: BiomeRegistry, terrains: TerrainRegistry
) -> GenerationResult:
	if p_map.generation.is_empty():
		return null
	var settings := GenerationSettings.new()
	settings.apply_dict(p_map.generation)
	return MapGenerator.generate(p_map.grid, settings, biomes, terrains)


func do() -> void:
	for command: SetCellsCommand in _cell_commands:
		command.do()
	map.generation = _after_generation.duplicate(true)
	map.map_seed = _after_seed


func undo() -> void:
	for i: int in range(_cell_commands.size() - 1, -1, -1):
		_cell_commands[i].undo()
	map.generation = _before_generation.duplicate(true)
	map.map_seed = _before_seed


func is_empty() -> bool:
	for command: SetCellsCommand in _cell_commands:
		if not command.is_empty():
			return false
	return _before_generation == _after_generation and _before_seed == _after_seed


func get_description() -> String:
	return "Generate map"


## Returns the codes (by grid index) layer [param layer_id] will hold after [method do]:
## for previews. Layers the command doesn't write keep their current codes.
func codes_after(layer_id: int) -> PackedInt32Array:
	if _layer_after.has(layer_id):
		return _layer_after[layer_id].duplicate()
	var layer: MapLayer = map.get_layer(layer_id)
	return layer.get_codes() if layer != null else PackedInt32Array()


## Returns the number of hexes changed, over all layers.
func hex_count() -> int:
	var total: int = 0
	for command: SetCellsCommand in _cell_commands:
		total += command.hex_count()
	return total


## What the previous generation left on [param layer] (codes by grid index): the previous
## result, or for a never-generated map the base layer's most common content and nothing
## on the other layers.
static func _baseline(layer: MapLayer, target: Target, previous: GenerationResult) -> PackedInt32Array:
	if previous != null:
		match target:
			Target.BASE:
				return previous.base
			Target.DETAILS:
				return previous.details
			_:
				return previous.objects
	var baseline := PackedInt32Array()
	baseline.resize(layer.get_codes().size())  # zero-filled: empty
	if target == Target.BASE:
		baseline.fill(_most_common_terrain(layer.get_codes()))
	return baseline


## Returns a code (variant 0) for the most common terrain in [param codes] (0 if mostly empty).
static func _most_common_terrain(codes: PackedInt32Array) -> int:
	var counts: Dictionary[int, int] = {}
	for code: int in codes:
		var terrain: int = code >> MapCell.VARIANT_BITS
		counts[terrain] = counts.get(terrain, 0) + 1
	var best: int = 0
	var best_count: int = -1
	for terrain: int in counts:
		if counts[terrain] > best_count:
			best = terrain
			best_count = counts[terrain]
	return best << MapCell.VARIANT_BITS


## Records the hexes of [param layer] that change to [param generated]. With a
## [param baseline] (KEEP_EDITS), hexes whose terrain differs from it are kept.
func _add_layer_changes(layer: MapLayer, generated: PackedInt32Array, baseline: PackedInt32Array) -> void:
	var current: PackedInt32Array = layer.get_codes()
	var keep_edits: bool = not baseline.is_empty()
	var indices := PackedInt32Array()
	var before := PackedInt32Array()
	var after := PackedInt32Array()
	for i: int in current.size():
		var code: int = current[i]
		if keep_edits and (code >> MapCell.VARIANT_BITS) != (baseline[i] >> MapCell.VARIANT_BITS):
			kept_hexes += 1
			continue
		if code != generated[i]:
			indices.append(i)
			before.append(code)
			after.append(generated[i])
			current[i] = generated[i]  # current is a copy: it becomes the layer after do()
	_layer_after[layer.id] = current
	if not indices.is_empty():
		_cell_commands.append(SetCellsCommand.from_codes(map, layer.id, get_description(), indices, before, after))
