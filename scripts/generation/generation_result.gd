class_name GenerationResult
## Output of [MapGenerator]: per-hex fields and cell codes for three layers, all indexed by
## grid index ([method HexGrid.index_of]). Applying it to a [MapData] is the caller's job.

var width: int
var height: int
## Normalised elevation: below [constant MapGenerator.SEA_LEVEL] is water.
var elevation := PackedFloat32Array()
## 0 (coldest) to 1 (hottest).
var temperature := PackedFloat32Array()
## 0 (driest) to 1 (wettest).
var moisture := PackedFloat32Array()
## Biome index into [member biome_ids] for land hexes; meaningless on water.
var biome := PackedByteArray()
var biome_ids: Array[StringName] = []
## Cell codes ([method MapCell.encode]) for the base terrain layer (water, land, hills,
## mountains), the terrain details layer (rivers) and the natural objects layer (forests).
var base := PackedInt32Array()
var details := PackedInt32Array()
var objects := PackedInt32Array()
var land_count: int = 0
var river_count: int = 0
var lake_count: int = 0


func _init(p_width: int, p_height: int) -> void:
	width = p_width
	height = p_height
	var count: int = width * height
	elevation.resize(count)
	temperature.resize(count)
	moisture.resize(count)
	biome.resize(count)
	base.resize(count)
	details.resize(count)
	objects.resize(count)


## Returns the number of hexes.
func cell_count() -> int:
	return width * height
