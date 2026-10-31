class_name HexSelection
## A set of selected axial hexes, with set operations and outline geometry. Pure data: it
## knows nothing about the map, so callers clip to the map before adding hexes.

## How new hexes combine with the current selection.
enum Mode { REPLACE, ADD, SUBTRACT }

const HEX_EDGES: int = 6

var _hexes: Dictionary[Vector2i, bool] = {}


## Returns the even-r offset rectangle (inclusive of both corners) spanned by axial hexes
## [param a] and [param b], in either order. Not clipped to any map.
static func offset_rect_between(a: Vector2i, b: Vector2i) -> Rect2i:
	var oa: Vector2i = HexCoordinates.axial_to_even_r(a)
	var ob: Vector2i = HexCoordinates.axial_to_even_r(b)
	var top_left := Vector2i(mini(oa.x, ob.x), mini(oa.y, ob.y))
	var bottom_right := Vector2i(maxi(oa.x, ob.x), maxi(oa.y, ob.y))
	return Rect2i(top_left, bottom_right - top_left + Vector2i.ONE)


## Returns the outline of the hexes whose even-r offset lies in [param rect] as segment
## pairs (for draw_multiline). Only the rectangle's border hexes are visited, so this stays
## cheap for large rectangles.
static func offset_rect_outline(rect: Rect2i, layout: HexLayout) -> PackedVector2Array:
	var border: Array[Vector2i] = []
	if rect.has_area():
		for row: int in range(rect.position.y, rect.end.y):
			var whole_row: bool = row == rect.position.y or row == rect.end.y - 1
			var step: int = 1 if whole_row else maxi(rect.size.x - 1, 1)
			for col: int in range(rect.position.x, rect.end.x, step):
				border.append(HexCoordinates.even_r_to_axial(Vector2i(col, row)))
	var inside: Dictionary[Vector2i, bool] = {}
	for hex: Vector2i in border:
		inside[hex] = true
	# Border hexes' neighbours that are inside the rectangle but not on the border lie
	# one step in; add the second ring so the lookup below sees them.
	for hex: Vector2i in border:
		for neighbour: Vector2i in HexCoordinates.neighbors(hex):
			if rect.has_point(HexCoordinates.axial_to_even_r(neighbour)):
				inside[neighbour] = true
	return _outline(border, layout, inside)


## Returns the axial offset to the neighbour across each edge i (corner i to corner i + 1)
## of [param layout], so outlines work in either orientation.
static func edge_neighbour_offsets(layout: HexLayout) -> Array[Vector2i]:
	var center: Vector2 = layout.hex_to_pixel(Vector2i.ZERO)
	var result: Array[Vector2i] = []
	for i: int in HEX_EDGES:
		# The neighbour's centre is twice the edge midpoint away.
		var across: Vector2 = layout.corner_offset(i) + layout.corner_offset((i + 1) % HEX_EDGES)
		result.append(layout.pixel_to_hex(center + across))
	return result


## Returns true if [param hex] is selected.
func has(hex: Vector2i) -> bool:
	return _hexes.has(hex)


## Returns the number of selected hexes.
func size() -> int:
	return _hexes.size()


## Returns true if nothing is selected.
func is_empty() -> bool:
	return _hexes.is_empty()


## Returns every selected hex (in no particular order).
func hexes() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(_hexes.keys())
	return result


## Returns one selected hex (the first added still selected), or Vector2i.ZERO if empty.
## Cheap even for huge selections.
func first() -> Vector2i:
	for hex: Vector2i in _hexes:
		return hex
	return Vector2i.ZERO


## Deselects everything. Returns true if anything was selected.
func clear() -> bool:
	if _hexes.is_empty():
		return false
	_hexes.clear()
	return true


## Combines [param new_hexes] (no duplicates) with the selection according to [param mode].
## Returns true if the selection changed.
func apply(new_hexes: Array[Vector2i], mode: Mode) -> bool:
	match mode:
		Mode.REPLACE:
			if _same_as(new_hexes):
				return false
			_hexes.clear()
			for hex: Vector2i in new_hexes:
				_hexes[hex] = true
			return true
		Mode.ADD:
			var before: int = _hexes.size()
			for hex: Vector2i in new_hexes:
				_hexes[hex] = true
			return _hexes.size() != before
		Mode.SUBTRACT:
			var removed: bool = false
			for hex: Vector2i in new_hexes:
				removed = _hexes.erase(hex) or removed
			return removed
	return false


## Returns the selection's outline as segment pairs (for draw_multiline): every hex edge
## whose neighbour across it is not selected. Holes and separate groups get their own outlines.
func outline(layout: HexLayout) -> PackedVector2Array:
	return _outline(hexes(), layout, _hexes)


func _same_as(new_hexes: Array[Vector2i]) -> bool:
	if new_hexes.size() != _hexes.size():
		return false
	for hex: Vector2i in new_hexes:
		if not _hexes.has(hex):
			return false
	return true


## Outline segments of the edges of [param candidates] whose neighbour is not in [param inside].
static func _outline(
	candidates: Array[Vector2i], layout: HexLayout, inside: Dictionary[Vector2i, bool]
) -> PackedVector2Array:
	var neighbours: Array[Vector2i] = edge_neighbour_offsets(layout)
	var corners := PackedVector2Array()
	for i: int in HEX_EDGES:
		corners.append(layout.corner_offset(i))
	var segments := PackedVector2Array()
	for hex: Vector2i in candidates:
		var center: Vector2 = layout.hex_to_pixel(hex)
		for i: int in HEX_EDGES:
			if not inside.has(hex + neighbours[i]):
				segments.append(center + corners[i])
				segments.append(center + corners[(i + 1) % HEX_EDGES])
	return segments
