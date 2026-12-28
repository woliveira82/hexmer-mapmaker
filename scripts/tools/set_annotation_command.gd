class_name SetAnnotationCommand
extends EditCommand
## Adds, changes or removes (null) the annotation on one hex of a layer. Stores only that
## hex's old and new annotation; undo puts the old one back.

var map: MapData
var layer_id: int
var hex: Vector2i

var _old: MapAnnotation
var _new: MapAnnotation
var _valid: bool


func _init(p_map: MapData, p_layer_id: int, p_hex: Vector2i, annotation: MapAnnotation) -> void:
	map = p_map
	layer_id = p_layer_id
	hex = p_hex
	_new = annotation if annotation != null and not annotation.is_empty() else null
	_valid = p_map.get_layer(p_layer_id) != null and p_map.grid.contains(p_hex)
	_old = p_map.get_annotation(p_layer_id, p_hex)


func do() -> void:
	map.set_annotation(layer_id, hex, _new)


func undo() -> void:
	map.set_annotation(layer_id, hex, _old)


## True when the layer or hex doesn't exist, or the annotation would not change.
func is_empty() -> bool:
	return not _valid or MapAnnotation.same(_old, _new)


func get_description() -> String:
	if _old == null:
		return "Add label"
	return "Delete label" if _new == null else "Edit label"
