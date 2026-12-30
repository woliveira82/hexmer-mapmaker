class_name LowDetailTerrain
extends Node2D
## Zoomed-out terrain, drawn on the GPU. Each visible layer is one map-sized rectangle whose
## shader (low_detail_terrain.gdshader) finds the exact hex under each screen pixel and
## colours it from a palette of terrain colours. A layer's cell codes are handed to the GPU
## as a texture with native copies only ([method MapLayer.get_codes] →
## [method PackedInt32Array.to_byte_array] → [Image]), so even a 1000 × 1000 map updates in
## milliseconds. OBJECT terrains are transparent here (the layer below shows through).
## Updates are batched: changes mark layers dirty, and the textures are rebuilt once, at the
## end of the frame, and only while [member active].

const SHADER: Shader = preload("res://scripts/rendering/low_detail_terrain.gdshader")

## Placeholder colour for terrain IDs the registry doesn't know (as in full detail).
var missing_color: Color = Color(1.0, 0.0, 1.0)

var _map: MapData
var _registry: TerrainRegistry
var _active: bool = false
var _views: Dictionary[int, LayerView] = {}
var _palette := ImageTexture.new()
## CPU copy of the palette (tiny), kept for [method get_palette_color].
var _palette_image: Image
var _palette_size: int = 0
var _palette_dirty: bool = true
var _layers_dirty: bool = true
var _flush_queued: bool = false


## One layer's rectangle, its material and its code texture.
class LayerView:
	extends RefCounted
	var node: Node2D
	var material: ShaderMaterial
	var codes := ImageTexture.new()
	var size := Vector2i.ZERO
	var dirty: bool = true
	## Times the codes were sent to the GPU (for tests).
	var uploads: int = 0


func _init() -> void:
	visible = false


## Draws [param map], resolving terrain colours through [param registry].
func set_map(map: MapData, registry: TerrainRegistry) -> void:
	for view: LayerView in _views.values():
		view.node.free()
	_views.clear()
	_map = map
	_registry = registry
	_palette_dirty = true
	_layers_dirty = true
	_queue_flush()


## Shows (and brings up to date) or hides the low-detail terrain.
func set_active(on: bool) -> void:
	if on == _active:
		return
	_active = on
	visible = on
	if on:
		flush()


## Returns true while the low-detail terrain is shown.
func is_active() -> bool:
	return _active


## Marks layer [param layer_id]'s content as changed.
func mark_layer_dirty(layer_id: int) -> void:
	var view: LayerView = _views.get(layer_id)
	if view != null:
		view.dirty = true
	_queue_flush()


## Marks the layer stack (order, visibility, added/removed layers) as changed.
func mark_layers_changed() -> void:
	_layers_dirty = true
	_queue_flush()


## Marks the terrain colours as changed (e.g. a sprite pack was loaded or removed).
func mark_palette_dirty() -> void:
	_palette_dirty = true
	_queue_flush()


## Applies pending changes now (normally done once at the end of the frame). Does nothing
## while inactive; activating applies them.
func flush() -> void:
	_flush_queued = false
	if not _active or _map == null:
		return
	if _layers_dirty:
		_sync_layers()
	if _palette_dirty or _palette_size != MapCell.terrain_index_count():
		_rebuild_palette()
	for view: LayerView in _views.values():
		if view.dirty and view.node.visible:
			_upload_codes(view)


## Returns the rectangle node drawing layer [param layer_id], or null (for tests).
func get_layer_node(layer_id: int) -> Node2D:
	var view: LayerView = _views.get(layer_id)
	return view.node if view != null else null


## Returns how many times layer [param layer_id]'s codes were sent to the GPU (for tests).
func get_upload_count(layer_id: int) -> int:
	var view: LayerView = _views.get(layer_id)
	return view.uploads if view != null else 0


## Returns the palette colour for interned terrain index [param index].
func get_palette_color(index: int) -> Color:
	return _palette_image.get_pixel(index, 0) if _palette_image != null else Color.TRANSPARENT


## Returns [param layer]'s cell codes as the shader's code texture image: one RGBA8 texel
## per hex (a little-endian int32 [method MapCell.encode] code), built with native copies.
static func codes_image(layer: MapLayer, grid: HexGrid) -> Image:
	return Image.create_from_data(grid.width, grid.height, false, Image.FORMAT_RGBA8, layer.get_codes().to_byte_array())


## Returns the palette image: one texel per interned terrain index with its colour from
## [param registry]; transparent for index 0 (empty) and OBJECT terrains,
## [param missing] for IDs the registry doesn't know.
static func palette_image(registry: TerrainRegistry, missing: Color) -> Image:
	var count: int = MapCell.terrain_index_count()
	var image := Image.create_empty(count, 1, false, Image.FORMAT_RGBA8)
	for index: int in range(1, count):
		var definition: TerrainDefinition = registry.get_definition(MapCell.terrain_id_at(index))
		var color: Color = missing
		if definition != null:
			color = Color.TRANSPARENT if definition.is_object() else definition.color
		image.set_pixel(index, 0, color)
	return image


## Returns the shader's map-space → fractional-axial mapping as [x column, y column, origin].
static func to_hex_columns(layout: HexLayout) -> Array[Vector2]:
	var origin: Vector2 = layout.pixel_to_hex_fractional(Vector2.ZERO)
	return [
		layout.pixel_to_hex_fractional(Vector2.RIGHT) - origin,
		layout.pixel_to_hex_fractional(Vector2.DOWN) - origin,
		origin,
	]


func _queue_flush() -> void:
	if _flush_queued or not _active:
		return
	_flush_queued = true
	flush.call_deferred()


## Makes one view per layer, in stack order (bottom first), visible like its layer.
func _sync_layers() -> void:
	_layers_dirty = false
	var layers: Array[MapLayer] = _map.get_layers()
	var ids: Dictionary[int, bool] = {}
	for layer: MapLayer in layers:
		ids[layer.id] = true
	for id: int in _views.keys():
		if not ids.has(id):
			_views[id].node.free()
			_views.erase(id)
	for i: int in layers.size():
		var layer: MapLayer = layers[i]
		var view: LayerView = _views.get(layer.id)
		if view == null:
			view = _make_view(layer)
			_views[layer.id] = view
		move_child(view.node, i)
		view.node.visible = layer.visible


func _make_view(layer: MapLayer) -> LayerView:
	var view := LayerView.new()
	view.material = ShaderMaterial.new()
	view.material.shader = SHADER
	var columns: Array[Vector2] = to_hex_columns(_map.layout)
	view.material.set_shader_parameter(&"to_hex_x", columns[0])
	view.material.set_shader_parameter(&"to_hex_y", columns[1])
	view.material.set_shader_parameter(&"to_hex_origin", columns[2])
	view.material.set_shader_parameter(&"grid_size", Vector2i(_map.grid.width, _map.grid.height))
	view.material.set_shader_parameter(&"even_q", _map.grid.offset_type == HexCoordinates.OffsetType.EVEN_Q)
	view.material.set_shader_parameter(&"codes", view.codes)
	view.material.set_shader_parameter(&"palette", _palette)
	view.node = Node2D.new()
	view.node.name = "Layer_%d" % layer.id
	view.node.material = view.material
	var bounds: Rect2 = _map.grid.bounds(_map.layout)
	var node: Node2D = view.node
	node.draw.connect(func() -> void: node.draw_rect(bounds, Color.WHITE))
	add_child(view.node)
	return view


func _upload_codes(view: LayerView) -> void:
	view.dirty = false
	var layer: MapLayer = _map.get_layer(_layer_id_of(view))
	if layer == null:
		return
	var size := Vector2i(_map.grid.width, _map.grid.height)
	var image: Image = codes_image(layer, _map.grid)
	if size == view.size:
		view.codes.update(image)
	else:
		view.codes.set_image(image)
		view.size = size
	view.uploads += 1


func _layer_id_of(view: LayerView) -> int:
	return _views.find_key(view)


## One texel per interned terrain index: its colour, transparent for empty and OBJECT terrains.
func _rebuild_palette() -> void:
	_palette_dirty = false
	_palette_size = MapCell.terrain_index_count()
	_palette_image = palette_image(_registry, missing_color)
	_palette.set_image(_palette_image)
