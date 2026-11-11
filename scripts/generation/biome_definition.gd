class_name BiomeDefinition
extends Resource
## A data-driven biome: the climate it covers (temperature and moisture, 0–1) and what it
## grows there: weighted base terrains and an optional forest/vegetation terrain for the
## natural objects layer. Stored as .tres files in res://resources/biomes/.

@export var id: StringName
@export var display_name: String
## Climate range this biome covers (inclusive). 0 = coldest / driest, 1 = hottest / wettest.
@export_range(0.0, 1.0) var min_temperature: float = 0.0
@export_range(0.0, 1.0) var max_temperature: float = 1.0
@export_range(0.0, 1.0) var min_moisture: float = 0.0
@export_range(0.0, 1.0) var max_moisture: float = 1.0
## Base terrain IDs; [member terrain_weights] gives their relative share (missing = 1).
@export var terrains: Array[StringName] = []
@export var terrain_weights: Array[float] = []
## Terrain placed on the natural objects layer (e.g. forest); empty for none.
@export var forest_terrain: StringName
## Share of the biome's land covered by [member forest_terrain] at 50 % forest density.
@export_range(0.0, 1.0) var forest_chance: float = 0.0


## Returns 0 if ([param temperature], [param moisture]) lies in this biome's range, else the
## squared distance to the range: smaller is a better match.
func climate_distance(temperature: float, moisture: float) -> float:
	var dt: float = maxf(0.0, maxf(min_temperature - temperature, temperature - max_temperature))
	var dm: float = maxf(0.0, maxf(min_moisture - moisture, moisture - max_moisture))
	return dt * dt + dm * dm


## Returns the base terrain for [param value] in 0–1 by walking the cumulative weights, so a
## smooth input (noise) gives contiguous patches. Empty if the biome has no terrains.
func pick_terrain(value: float) -> StringName:
	if terrains.is_empty():
		return &""
	var total: float = 0.0
	for i: int in terrains.size():
		total += _weight(i)
	var target: float = clampf(value, 0.0, 1.0) * total
	var running: float = 0.0
	for i: int in terrains.size():
		running += _weight(i)
		if target <= running:
			return terrains[i]
	return terrains[terrains.size() - 1]


func _weight(index: int) -> float:
	return maxf(0.0, terrain_weights[index]) if index < terrain_weights.size() else 1.0
