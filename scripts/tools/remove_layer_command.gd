class_name RemoveLayerCommand
extends EditCommand
## Deletes a layer. The layer object (with its cells) is kept, so undo puts it back at the
## same stack index with the same ID.

var map: MapData

var _layer: MapLayer
var _index: int


func _init(p_map: MapData, p_layer_id: int) -> void:
	map = p_map
	_layer = p_map.get_layer(p_layer_id)
	_index = p_map.layer_index(p_layer_id)


func do() -> void:
	map.remove_layer(_layer.id)


func undo() -> void:
	map.insert_layer(_layer, _index)


## True when the layer doesn't exist.
func is_empty() -> bool:
	return _layer == null


func get_description() -> String:
	return "Delete layer \"%s\"" % _layer.name if _layer != null else "Delete layer"
