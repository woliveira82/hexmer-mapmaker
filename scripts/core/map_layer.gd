class_name MapLayer
## One map layer: its display state and its cell content, stored densely as one
## [MapCell] code per hex (see [method MapCell.encode]) indexed by offset coordinates
## ([code]row * width + col[/code], as [method HexGrid.index_of] returns).
## Locking is editor policy: tools must check [member locked]; the layer itself does not.
## A layer also holds its annotations ([MapAnnotation]), at most one per hex.

## Unique within its [MapData]; stable across renames and reordering.
var id: int
var name: String
var visible: bool = true
var locked: bool = false

var _width: int
var _height: int
var _offset_type: HexCoordinates.OffsetType
var _codes := PackedInt32Array()
var _count: int = 0
var _annotations: Dictionary[Vector2i, MapAnnotation] = {}


func _init(p_id: int, p_name: String, grid: HexGrid) -> void:
	id = p_id
	name = p_name
	_width = grid.width
	_height = grid.height
	_offset_type = grid.offset_type
	_codes.resize(grid.cell_count())


## Returns an independent copy for [param grid], which must equal this layer's grid.
func duplicate(grid: HexGrid) -> MapLayer:
	var copy := MapLayer.new(id, name, grid)
	copy.visible = visible
	copy.locked = locked
	copy._codes = _codes.duplicate()
	copy._count = _count
	copy._annotations = _annotations.duplicate()
	return copy


## Returns the cell at [param hex], or null if it is empty or off the layer.
func get_cell(hex: Vector2i) -> MapCell:
	var index: int = _index_of(hex)
	return MapCell.decode(_codes[index]) if index >= 0 else null


## Sets the cell at [param hex]; null clears it. Hexes off the layer are ignored.
func set_cell(hex: Vector2i, cell: MapCell) -> void:
	var index: int = _index_of(hex)
	if index >= 0:
		_write(index, MapCell.encode(cell))


## Sets every hex to [param cell] (null clears the layer).
func fill_all(cell: MapCell) -> void:
	var code: int = MapCell.encode(cell)
	_codes.fill(code)
	_count = 0 if code == MapCell.EMPTY else _codes.size()


## Returns the number of non-empty hexes.
func cell_count() -> int:
	return _count


## Returns every non-empty hex, row by row.
func used_hexes() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for index: int in _codes.size():
		if _codes[index] != MapCell.EMPTY:
			result.append(_hex_at(index))
	return result


# --- Annotations ----------------------------------------------------------------------------

## Returns the annotation at [param hex], or null.
func get_annotation(hex: Vector2i) -> MapAnnotation:
	return _annotations.get(hex)


## Sets the annotation at [param hex]; null or an empty annotation removes it. Hexes off the
## layer are ignored. Returns true if [param hex] is on the layer.
func set_annotation(hex: Vector2i, annotation: MapAnnotation) -> bool:
	if _index_of(hex) < 0:
		return false
	if annotation == null or annotation.is_empty():
		_annotations.erase(hex)
	else:
		_annotations[hex] = annotation
	return true


## Returns the annotations by hex (a copy; the annotations themselves are immutable).
func get_annotations() -> Dictionary[Vector2i, MapAnnotation]:
	return _annotations.duplicate()


## Returns the number of annotations.
func annotation_count() -> int:
	return _annotations.size()


# --- Bulk access by grid index (for tools and renderers) ------------------------------------

## Returns a copy of the cell codes, indexed by grid index (a fast native copy; GDScript
## shares packed arrays by reference, so the layer's own array is never handed out).
func get_codes() -> PackedInt32Array:
	return _codes.duplicate()


## Returns the code at grid [param index].
func get_code(index: int) -> int:
	return _codes[index]


## Replaces the whole content with [param codes] (one per grid index; copied). Returns
## false, changing nothing, if the size does not match the layer.
func set_all_codes(codes: PackedInt32Array) -> bool:
	if codes.size() != _codes.size():
		return false
	_codes = codes.duplicate()
	_count = _codes.size() - _codes.count(MapCell.EMPTY)
	return true


## Writes [param codes][i] at grid index [param indices][i] for every i. Indices must be on
## the layer (callers derive them from the grid).
func write_codes(indices: PackedInt32Array, codes: PackedInt32Array) -> void:
	assert(indices.size() == codes.size(), "indices and codes must match")
	var count: int = _count
	for i: int in indices.size():
		var index: int = indices[i]
		var code: int = codes[i]
		var old: int = _codes[index]
		if old == code:
			continue
		if old == MapCell.EMPTY:
			count += 1
		elif code == MapCell.EMPTY:
			count -= 1
		_codes[index] = code
	_count = count


func _write(index: int, code: int) -> void:
	var old: int = _codes[index]
	if old == MapCell.EMPTY and code != MapCell.EMPTY:
		_count += 1
	elif old != MapCell.EMPTY and code == MapCell.EMPTY:
		_count -= 1
	_codes[index] = code


func _index_of(hex: Vector2i) -> int:
	var offset: Vector2i = HexCoordinates.axial_to_offset(hex, _offset_type)
	if offset.x < 0 or offset.x >= _width or offset.y < 0 or offset.y >= _height:
		return -1
	return offset.y * _width + offset.x


@warning_ignore("integer_division")
func _hex_at(index: int) -> Vector2i:
	return HexCoordinates.offset_to_axial(Vector2i(index % _width, index / _width), _offset_type)
