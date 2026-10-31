class_name MoveLayerCommand
extends EditCommand
## Moves a layer to another stack index (0 = bottom). Undo moves it back.

var map: MapData
var layer_id: int

var _from: int
var _to: int


## [param new_index] is clamped to the stack.
func _init(p_map: MapData, p_layer_id: int, new_index: int) -> void:
	map = p_map
	layer_id = p_layer_id
	_from = p_map.layer_index(p_layer_id)
	_to = clampi(new_index, 0, p_map.layer_count() - 1)


func do() -> void:
	map.move_layer(layer_id, _to)


func undo() -> void:
	map.move_layer(layer_id, _from)


## True when the layer doesn't exist or is already at the target index.
func is_empty() -> bool:
	return _from < 0 or _from == _to


func get_description() -> String:
	var layer: MapLayer = map.get_layer(layer_id)
	return "Move layer \"%s\"" % layer.name if layer != null else "Move layer"
