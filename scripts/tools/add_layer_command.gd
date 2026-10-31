class_name AddLayerCommand
extends EditCommand
## Adds an empty layer at a stack index. Undo removes it; redo re-inserts the same layer
## (same ID), so later commands that refer to it stay valid.

var map: MapData
## The layer added; null until the first [method do].
var layer: MapLayer

var _name: String
var _index: int


## [param index] is the stack index to insert at (-1 = top).
func _init(p_map: MapData, p_name: String, p_index: int = -1) -> void:
	map = p_map
	_name = p_name
	_index = p_index


func do() -> void:
	if layer == null:
		layer = map.add_layer(_name, _index)
	else:
		map.insert_layer(layer, _index)


func undo() -> void:
	map.remove_layer(layer.id)


func get_description() -> String:
	return "Add layer \"%s\"" % _name
