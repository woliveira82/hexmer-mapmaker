class_name TerrainChunk
extends Node2D
## Draws one block of hexes across all visible layers, in one of two passes: the ground pass
## draws TERRAIN cells clipped to their hexagons; the [member object_pass] draws OBJECT cells
## as whole sprites (scaled, offset, rotated/mirrored per hex), and its chunks sit above all
## ground chunks so objects that reach into a neighbouring chunk aren't covered by its terrain.
## Layers are drawn bottom first; within a layer, cells sharing a texture are sent as one
## triangle array, and textureless cells as one coloured array.
## In [member low_detail] mode (zoomed far out) the ground pass instead draws one pixel per hex
## in the terrain's colour, which is far cheaper to build; the object pass draws nothing.


## Triangles for one texture (or none) on one layer.
class Batch:
	## Hexes (ground pass) or objects (object pass) in the batch.
	var item_count: int = 0
	var layer_id: int
	## Null for flat placeholder colours.
	var texture: Texture2D
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	## Number of hexes (or objects) in the batch.
	func hex_count() -> int:
		return item_count


const HEX_CORNERS: int = 6
## Texture corners of an object quad, in the order of its points.
const OBJECT_UVS: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]

## Map-space bounding box of the hexes this chunk covers.
var bounds: Rect2

## True for the object pass (OBJECT cells only), false for the ground pass (everything else).
var object_pass: bool = false

## When true, draws one flat-coloured pixel per hex instead of sprites.
var low_detail: bool = false:
	set(value):
		if value != low_detail:
			low_detail = value
			queue_redraw()

## Placeholder colour for terrain IDs the registry doesn't know.
var missing_color: Color = Color(1.0, 0.0, 1.0)

var _map: MapData
var _registry: TerrainRegistry
var _hexes: Array[Vector2i] = []
var _offset_rect: Rect2i


## Sets what to draw: the hexes of [param map] whose even-r offset lies in
## [param offset_rect] (clipped to the map), resolved through [param registry].
func setup(map: MapData, registry: TerrainRegistry, offset_rect: Rect2i) -> void:
	_map = map
	_registry = registry
	_offset_rect = offset_rect.intersection(Rect2i(0, 0, map.grid.width, map.grid.height))
	_hexes.clear()
	bounds = map.layout.offset_rect_bounds(_offset_rect)
	queue_redraw()


## Returns the hexes this chunk covers, row by row. Built on first use, so chunks that are
## never drawn cost almost nothing to set up.
func get_hexes() -> Array[Vector2i]:
	if _hexes.is_empty() and _offset_rect.has_area():
		_hexes = _map.grid.cells_in_offset_rect(_offset_rect)
	return _hexes


## Builds the draw batches from the current map content, bottom layer first.
func build_batches() -> Array[Batch]:
	var result: Array[Batch] = []
	if _map == null:
		return result
	var layout: HexLayout = _map.layout
	var corner_offsets: PackedVector2Array = []
	for i: int in HEX_CORNERS:
		corner_offsets.append(layout.corner_offset(i))
	# Per placement index: hex-corner UVs (ground) — the square texture spans the hex's
	# 2·size bounding square, rotated/mirrored as the placement says.
	var placement_uvs: Dictionary[int, PackedVector2Array] = {}
	for layer: MapLayer in _map.get_layers():
		if not layer.visible or layer.cell_count() == 0:
			continue
		var by_texture: Dictionary[Texture2D, Batch] = {}
		var flat: Batch = null
		for hex: Vector2i in get_hexes():
			var cell: MapCell = layer.get_cell(hex)
			if cell == null:
				continue
			var definition: TerrainDefinition = _registry.get_definition(cell.terrain_id)
			var is_object: bool = definition != null and definition.is_object()
			if is_object != object_pass:
				continue
			var texture: Texture2D = definition.get_variant_texture(cell.variant) if definition != null else null
			var batch: Batch
			if texture != null:
				batch = by_texture.get(texture)
				if batch == null:
					batch = _new_batch(layer.id, texture)
					by_texture[texture] = batch
					result.append(batch)
			else:
				if flat == null:
					flat = _new_batch(layer.id, null)
					result.append(flat)
				batch = flat
			var center: Vector2 = layout.hex_to_pixel(hex)
			var placement: int = definition.placement_index(hex) if definition != null else 0
			if is_object:
				_append_object(batch, center, layout.hex_size, definition, placement, texture != null, corner_offsets)
			elif texture != null:
				if not placement_uvs.has(placement):
					placement_uvs[placement] = _corner_uvs(corner_offsets, layout.hex_size, placement)
				_append_polygon(batch, center, corner_offsets, placement_uvs[placement], Color.WHITE)
			else:
				var color: Color = definition.color if definition != null else missing_color
				_append_polygon(batch, center, corner_offsets, PackedVector2Array(), color)
	return result


## Builds the low-detail image: one pixel per hex in offset order (col, row from the chunk's
## corner), coloured by the topmost visible layer's terrain; transparent where all are empty.
func build_low_detail_image() -> Image:
	var image := Image.create_empty(maxi(_offset_rect.size.x, 1), maxi(_offset_rect.size.y, 1), false, Image.FORMAT_RGBA8)
	if _map == null:
		return image
	var colors: Dictionary[MapCell, Color] = {}
	for layer: MapLayer in _map.get_layers():
		if not layer.visible or layer.cell_count() == 0:
			continue
		# _hexes runs row by row over _offset_rect, so pixels follow the same order.
		var pixel := Vector2i.ZERO
		for hex: Vector2i in get_hexes():
			var cell: MapCell = layer.get_cell(hex)
			if cell != null and not _is_object(cell):
				if not colors.has(cell):
					colors[cell] = _cell_color(cell)
				image.set_pixelv(pixel, colors[cell])
			pixel.x += 1
			if pixel.x == _offset_rect.size.x:
				pixel = Vector2i(0, pixel.y + 1)
	return image


## Returns the transform from low-detail image pixels to map space: pixel centres land within
## a quarter hex of their hex centres (even-r rows alternate a half-hex shift, which an
## image can't follow; invisible at low-detail zoom).
func get_low_detail_transform() -> Transform2D:
	var layout: HexLayout = _map.layout
	var corner: Vector2i = _offset_rect.position
	var origin: Vector2 = layout.hex_to_pixel(HexCoordinates.even_r_to_axial(corner))
	var x_axis: Vector2 = layout.hex_to_pixel(HexCoordinates.even_r_to_axial(corner + Vector2i(1, 0))) - origin
	# Two rows down skips the alternating shift; then split the odd-row shift between both rows.
	var y_axis: Vector2 = (layout.hex_to_pixel(HexCoordinates.even_r_to_axial(corner + Vector2i(0, 2))) - origin) / 2.0
	var odd_row_shift: Vector2 = layout.hex_to_pixel(HexCoordinates.even_r_to_axial(corner + Vector2i(0, 1))) - origin - y_axis
	return Transform2D(x_axis, y_axis, origin + odd_row_shift * 0.5 - (x_axis + y_axis) * 0.5)


func _draw() -> void:
	if low_detail:
		if not object_pass:
			_draw_low_detail()
	else:
		_draw_batches()


func _draw_low_detail() -> void:
	if not _offset_rect.has_area():
		return
	draw_set_transform_matrix(get_low_detail_transform())
	draw_texture(ImageTexture.create_from_image(build_low_detail_image()), Vector2.ZERO)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _is_object(cell: MapCell) -> bool:
	var definition: TerrainDefinition = _registry.get_definition(cell.terrain_id)
	return definition != null and definition.is_object()


func _cell_color(cell: MapCell) -> Color:
	var definition: TerrainDefinition = _registry.get_definition(cell.terrain_id)
	return definition.color if definition != null else missing_color


func _draw_batches() -> void:
	var canvas_item: RID = get_canvas_item()
	for batch: Batch in build_batches():
		var texture_rid: RID = batch.texture.get_rid() if batch.texture != null else RID()
		RenderingServer.canvas_item_add_triangle_array(
			canvas_item, batch.indices, batch.points, batch.colors, batch.uvs,
			PackedInt32Array(), PackedFloat32Array(), texture_rid)


func _new_batch(layer_id: int, texture: Texture2D) -> Batch:
	var batch := Batch.new()
	batch.layer_id = layer_id
	batch.texture = texture
	return batch


## Returns the UVs of the hex corners for placement [param placement]: the sprite-local
## position of each corner, mapped into the texture square that spans 2·[param hex_size].
static func _corner_uvs(corner_offsets: PackedVector2Array, hex_size: Vector2, placement: int) -> PackedVector2Array:
	var to_sprite: Transform2D = TerrainDefinition.placement_transform(placement).affine_inverse()
	var uvs := PackedVector2Array()
	for offset: Vector2 in corner_offsets:
		uvs.append((to_sprite * offset) / (hex_size * 2.0) + Vector2(0.5, 0.5))
	return uvs


## Appends a polygon around [param center] as a triangle fan from its first point. Without
## [param uvs], every point gets UV (0, 0) (flat colour batches).
func _append_polygon(
	batch: Batch, center: Vector2, offsets: PackedVector2Array, uvs: PackedVector2Array, color: Color
) -> void:
	var first: int = batch.points.size()
	for i: int in offsets.size():
		batch.points.append(center + offsets[i])
		batch.uvs.append(uvs[i] if not uvs.is_empty() else Vector2.ZERO)
		batch.colors.append(color)
	for i: int in range(1, offsets.size() - 1):
		batch.indices.append(first)
		batch.indices.append(first + i)
		batch.indices.append(first + i + 1)
	batch.item_count += 1


## Appends an OBJECT: its sprite as a quad spanning sprite_scale × the hex's 2·size square,
## centred at the hex centre + sprite_offset × size, rotated/mirrored by [param placement];
## without a sprite, a small hexagon in the definition's colour.
func _append_object(
	batch: Batch, center: Vector2, hex_size: Vector2, definition: TerrainDefinition,
	placement: int, has_texture: bool, corner_offsets: PackedVector2Array
) -> void:
	var anchor: Vector2 = center + definition.sprite_offset * hex_size
	if not has_texture:
		var small := PackedVector2Array()
		for offset: Vector2 in corner_offsets:
			small.append(offset * TerrainDefinition.OBJECT_PLACEHOLDER_SCALE)
		_append_polygon(batch, anchor, small, PackedVector2Array(), definition.color)
		return
	var to_map: Transform2D = TerrainDefinition.placement_transform(placement)
	var half: Vector2 = hex_size * definition.sprite_scale
	var quad := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		quad.append(to_map * (corner * half))
	_append_polygon(batch, anchor, quad, PackedVector2Array(OBJECT_UVS), Color.WHITE)
