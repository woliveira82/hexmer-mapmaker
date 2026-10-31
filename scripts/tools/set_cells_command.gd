class_name SetCellsCommand
extends EditCommand
## Sets cells on one layer and remembers what they were. Used for painting, erasing and filling.
## Stores only the affected hexes, as parallel packed arrays of grid indices and
## [MapCell] codes before and after (0 = empty), so even million-hex fills stay compact.

var map: MapData
var layer_id: int
var description: String

var _indices := PackedInt32Array()
var _before := PackedInt32Array()
var _after := PackedInt32Array()
## Grid index → position in the arrays, for [method add_change]. Built lazily, so bulk
## commands made by [method from_codes] never pay for it.
var _slots: Dictionary[int, int] = {}


func _init(p_map: MapData, p_layer_id: int, p_description: String = "Edit") -> void:
	map = p_map
	layer_id = p_layer_id
	description = p_description


## Returns a command that sets every hex in [param hexes] to [param cell].
## Hexes outside the map or already holding the same content are left out;
## a missing or locked layer gives an empty command.
static func paint(p_map: MapData, p_layer_id: int, hexes: Array[Vector2i], cell: MapCell) -> SetCellsCommand:
	var command := SetCellsCommand.new(p_map, p_layer_id, "Paint")
	var layer: MapLayer = p_map.get_layer(p_layer_id)
	if layer == null or layer.locked:
		return command
	for hex: Vector2i in hexes:
		var current: MapCell = layer.get_cell(hex)
		if p_map.grid.contains(hex) and not cell.equals(current):
			command.add_change(hex, current, cell)
	return command


## Returns a command that clears every hex in [param hexes] on the layer.
## Hexes that are already empty are left out; a missing or locked layer gives an empty command.
static func erase(p_map: MapData, p_layer_id: int, hexes: Array[Vector2i]) -> SetCellsCommand:
	var command := SetCellsCommand.new(p_map, p_layer_id, "Erase")
	var layer: MapLayer = p_map.get_layer(p_layer_id)
	if layer == null or layer.locked:
		return command
	for hex: Vector2i in hexes:
		var current: MapCell = layer.get_cell(hex)
		if current != null:
			command.add_change(hex, current, null)
	return command


## Returns a command from parallel arrays of distinct grid [param indices] and the cell codes
## [param before] and [param after] them (see [method MapCell.encode]). The command takes
## the arrays over (GDScript shares packed arrays by reference): don't modify them afterwards.
static func from_codes(
	p_map: MapData, p_layer_id: int, p_description: String,
	indices: PackedInt32Array, before: PackedInt32Array, after: PackedInt32Array
) -> SetCellsCommand:
	assert(indices.size() == before.size() and indices.size() == after.size(), "arrays must match")
	var command := SetCellsCommand.new(p_map, p_layer_id, p_description)
	command._indices = indices
	command._before = before
	command._after = after
	return command


## Records that [param hex] goes from [param before] to [param after]. If the hex is already
## recorded, its original [code]before[/code] is kept and only [code]after[/code] is updated.
## Hexes outside the map are ignored.
func add_change(hex: Vector2i, before: MapCell, after: MapCell) -> void:
	var index: int = map.grid.index_of(hex)
	if index >= 0:
		_add_code_change(index, MapCell.encode(before), MapCell.encode(after))


## Folds [param other] (a later edit on the same layer) into this command, so a drag
## stroke undoes as one step. Returns false if the layers differ.
func merge(other: SetCellsCommand) -> bool:
	if other.map != map or other.layer_id != layer_id:
		return false
	for i: int in other._indices.size():
		_add_code_change(other._indices[i], other._before[i], other._after[i])
	return true


## Returns the hexes this command changes.
func get_hexes() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.resize(_indices.size())
	for i: int in _indices.size():
		result[i] = map.grid.hex_at(_indices[i])
	return result


## Returns the number of hexes this command touches.
func hex_count() -> int:
	return _indices.size()


func do() -> void:
	map.set_codes(layer_id, _indices, _after)


func undo() -> void:
	map.set_codes(layer_id, _indices, _before)


## True when no hex actually changes (including hexes painted and then restored in one stroke).
func is_empty() -> bool:
	return _before == _after


func get_description() -> String:
	var count: int = _indices.size()
	return "%s %d %s" % [description, count, "hex" if count == 1 else "hexes"]


func _add_code_change(index: int, before: int, after: int) -> void:
	if _slots.size() != _indices.size():
		_slots.clear()
		for i: int in _indices.size():
			_slots[_indices[i]] = i
	var slot: int = _slots.get(index, -1)
	if slot >= 0:
		_after[slot] = after
		return
	_slots[index] = _indices.size()
	_indices.append(index)
	_before.append(before)
	_after.append(after)
