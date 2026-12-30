class_name MapCell
## Content of one hex on one layer: a terrain ID plus a variant index.
## Immutable: change a cell by replacing it, so undo commands can keep references.
##
## Layers store cells as int codes (see [method encode]): 0 is empty, otherwise the terrain
## index in the high bits and the variant in the low [constant VARIANT_BITS] bits. Terrain
## indexes are interned process-wide; they are a storage detail, never saved to files.

const VARIANT_BITS: int = 16
const VARIANT_MASK: int = (1 << VARIANT_BITS) - 1
## Code of an empty hex.
const EMPTY: int = 0

## Interned terrain IDs; index 0 is reserved so that code 0 means empty.
static var _terrain_ids: Array[StringName] = [&""]
static var _terrain_indexes: Dictionary[StringName, int] = {}
## One shared cell per code, so decoding never allocates.
static var _by_code: Dictionary[int, MapCell] = {}

var terrain_id: StringName
var variant: int


func _init(p_terrain_id: StringName, p_variant: int = 0) -> void:
	terrain_id = p_terrain_id
	variant = p_variant


## Returns the storage code of [param cell] (0 for null). Variants are clamped to
## 0..[constant VARIANT_MASK].
static func encode(cell: MapCell) -> int:
	if cell == null:
		return EMPTY
	return (terrain_index(cell.terrain_id) << VARIANT_BITS) | clampi(cell.variant, 0, VARIANT_MASK)


## Returns the shared cell for [param code], or null for [constant EMPTY].
static func decode(code: int) -> MapCell:
	if code == EMPTY:
		return null
	var cell: MapCell = _by_code.get(code)
	if cell == null:
		cell = MapCell.new(_terrain_ids[code >> VARIANT_BITS], code & VARIANT_MASK)
		_by_code[code] = cell
	return cell


## Returns the interned index of [param id] (registering it if new). Codes with the same
## terrain share [code]code >> VARIANT_BITS[/code], which tools use to match terrain while
## ignoring variants. The empty ID maps to 0.
static func terrain_index(id: StringName) -> int:
	if id.is_empty():
		return 0
	var index: int = _terrain_indexes.get(id, -1)
	if index < 0:
		index = _terrain_ids.size()
		_terrain_ids.append(id)
		_terrain_indexes[id] = index
	return index


## Returns how many terrain indexes are interned, including the reserved index 0.
static func terrain_index_count() -> int:
	return _terrain_ids.size()


## Returns the terrain ID with interned [param index] (the empty ID for 0 or out of range).
static func terrain_id_at(index: int) -> StringName:
	return _terrain_ids[index] if index > 0 and index < _terrain_ids.size() else &""


## Returns a copy of the interned terrain IDs by index, for threads: the table itself may
## grow at any time.
static func terrain_ids() -> Array[StringName]:
	return _terrain_ids.duplicate()


## Returns true if [param other] has the same content.
func equals(other: MapCell) -> bool:
	return other != null and other.terrain_id == terrain_id and other.variant == variant
