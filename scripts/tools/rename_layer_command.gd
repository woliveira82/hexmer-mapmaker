class_name RenameLayerCommand
extends EditCommand
## Renames a layer. Undo restores the old name.

var map: MapData
var layer_id: int

var _old_name: String
var _new_name: String
var _found: bool


func _init(p_map: MapData, p_layer_id: int, new_name: String) -> void:
	map = p_map
	layer_id = p_layer_id
	_new_name = new_name
	var layer: MapLayer = p_map.get_layer(p_layer_id)
	_found = layer != null
	_old_name = layer.name if _found else ""


func do() -> void:
	map.rename_layer(layer_id, _new_name)


func undo() -> void:
	map.rename_layer(layer_id, _old_name)


## True when the layer doesn't exist or already has the new name.
func is_empty() -> bool:
	return not _found or _old_name == _new_name


func get_description() -> String:
	return "Rename layer \"%s\"" % _old_name
