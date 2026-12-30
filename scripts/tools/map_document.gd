class_name MapDocument
## The open project: which [MapData] is being edited, the file it belongs to and whether it
## has unsaved changes. Any change the map reports (cells, whole layers, layer stack or
## flags, annotations) marks it dirty; saving or opening marks it clean. Undoing back to the saved
## state still counts as a change.

## Emitted when [member path] or [member is_dirty] changes.
signal changed

const UNTITLED: String = "Untitled"

var map: MapData
## Absolute path of the project file; empty for a map that was never saved.
var path: String = ""
var is_dirty: bool = false
## Goes up with every change, so a copy of the map can be told to be out of date.
var revision: int = 0


## Starts tracking [param p_map], saved at [param p_path] (empty = never saved), as clean.
func attach(p_map: MapData, p_path: String = "") -> void:
	if map != null:
		map.cells_changed.disconnect(_on_cells_changed)
		map.layer_content_changed.disconnect(_on_layer_content_changed)
		map.layers_changed.disconnect(mark_dirty)
		map.annotations_changed.disconnect(_on_annotations_changed)
	map = p_map
	map.cells_changed.connect(_on_cells_changed)
	map.layer_content_changed.connect(_on_layer_content_changed)
	map.layers_changed.connect(mark_dirty)
	map.annotations_changed.connect(_on_annotations_changed)
	path = p_path
	is_dirty = false
	revision += 1
	changed.emit()


## Marks the map clean and saved at [param saved_path].
func mark_saved(saved_path: String) -> void:
	path = saved_path
	is_dirty = false
	changed.emit()


## Marks the map as having unsaved changes.
func mark_dirty() -> void:
	revision += 1
	if not is_dirty:
		is_dirty = true
		changed.emit()


## Returns true if the map has a file (so Save doesn't need to ask where).
func has_path() -> bool:
	return not path.is_empty()


## Returns the file name, or [constant UNTITLED].
func display_name() -> String:
	return path.get_file() if has_path() else UNTITLED


## Returns the name with a trailing "*" when there are unsaved changes.
func title() -> String:
	return display_name() + ("*" if is_dirty else "")


func _on_cells_changed(_layer_id: int, _hexes: Array[Vector2i]) -> void:
	mark_dirty()


func _on_layer_content_changed(_layer_id: int) -> void:
	mark_dirty()


func _on_annotations_changed(_layer_id: int, _hex: Vector2i) -> void:
	mark_dirty()
