class_name TerrainRenderer
extends Node2D
## Draws the terrain of a [MapData] in [member chunk_size] × [member chunk_size] offset-cell
## [TerrainChunk]s. Reads the map, never edits it. Cell edits redraw only the chunks they
## touch; layer changes (visibility, order, removal) redraw all chunks. Chunks outside the
## view given to [method set_view] are hidden, so Godot skips drawing them until they are
## shown again (it redraws a chunk whenever it becomes visible). When hexes are smaller than
## [member detail_min_hex_pixels] on screen, all chunks are hidden and a [LowDetailTerrain]
## draws flat terrain colours on the GPU instead (objects are not drawn then).
## OBJECT cells are drawn by a second set of chunks added after all ground chunks, so objects
## always draw above terrain (see [member TerrainChunk.object_pass]).

## Chunk edge length in offset cells.
@export_range(1, 128) var chunk_size: int = 16
## Below this on-screen hex radius (pixels), flat colours replace sprites.
@export var detail_min_hex_pixels: float = 4.0

var _map: MapData
var _registry: TerrainRegistry
var _chunks: Dictionary[Vector2i, TerrainChunk] = {}
var _object_chunks: Dictionary[Vector2i, TerrainChunk] = {}
var _view_rect: Rect2
var _has_view: bool = false
var _low_detail: bool = false
var _low_detail_view := LowDetailTerrain.new()


func _init() -> void:
	_low_detail_view.name = "LowDetail"
	add_child(_low_detail_view)


## Sets the map to draw and the registry that resolves its terrain IDs, then rebuilds all chunks.
func set_map(map: MapData, registry: TerrainRegistry) -> void:
	if _map != null:
		_map.cells_changed.disconnect(_on_cells_changed)
		_map.layer_content_changed.disconnect(_on_layer_content_changed)
		_map.layers_changed.disconnect(redraw_all)
	_map = map
	_registry = registry
	_rebuild_chunks()
	if _map != null:
		_low_detail_view.set_map(_map, _registry)
	if _map != null:
		_map.cells_changed.connect(_on_cells_changed)
		_map.layer_content_changed.connect(_on_layer_content_changed)
		_map.layers_changed.connect(redraw_all)


## Returns the GPU view used when zoomed far out.
func get_low_detail_view() -> LowDetailTerrain:
	return _low_detail_view


## Shows only the chunks overlapping [param view_rect] (map space), and picks the detail
## level from [param zoom_level]. Until this is called, all chunks are shown in full detail.
func set_view(view_rect: Rect2, zoom_level: float) -> void:
	_view_rect = view_rect
	_has_view = true
	_low_detail = _map != null and _map.layout.hex_size.x * zoom_level < detail_min_hex_pixels
	_low_detail_view.set_active(_low_detail)
	for chunk: TerrainChunk in _all_chunks():
		_apply_view(chunk)


## Returns true if chunks are drawn in low-detail mode.
func is_low_detail() -> bool:
	return _low_detail


## Returns the object-pass chunk nodes (same blocks as [method get_chunks]).
func get_object_chunks() -> Array[TerrainChunk]:
	var result: Array[TerrainChunk] = []
	result.assign(_object_chunks.values())
	return result


## Returns the ground chunk nodes.
func get_chunks() -> Array[TerrainChunk]:
	var result: Array[TerrainChunk] = []
	result.assign(_chunks.values())
	return result


## Returns the chunk that draws [param hex], or null if the hex is outside the map.
func get_chunk_for(hex: Vector2i) -> TerrainChunk:
	return _chunks.get(_chunk_key(hex))


## Queues a redraw of everything, e.g. after the layer stack or the terrain library changed.
func redraw_all() -> void:
	for chunk: TerrainChunk in _all_chunks():
		chunk.queue_redraw()
	_low_detail_view.mark_layers_changed()
	_low_detail_view.mark_palette_dirty()


## Returns the distinct chunks that draw any of [param hexes].
func get_chunks_for(hexes: Array[Vector2i]) -> Array[TerrainChunk]:
	var touched: Dictionary[Vector2i, bool] = {}
	for hex: Vector2i in hexes:
		touched[_chunk_key(hex)] = true
	var result: Array[TerrainChunk] = []
	for key: Vector2i in touched:
		var chunk: TerrainChunk = _chunks.get(key)
		if chunk != null:
			result.append(chunk)
	return result


func _on_cells_changed(layer_id: int, hexes: Array[Vector2i]) -> void:
	_low_detail_view.mark_layer_dirty(layer_id)
	var touched: Dictionary[Vector2i, bool] = {}
	for hex: Vector2i in hexes:
		touched[_chunk_key(hex)] = true
	for key: Vector2i in touched:
		for chunks: Dictionary[Vector2i, TerrainChunk] in [_chunks, _object_chunks]:
			var chunk: TerrainChunk = chunks.get(key)
			if chunk != null:
				chunk.queue_redraw()


func _on_layer_content_changed(layer_id: int) -> void:
	for chunk: TerrainChunk in _all_chunks():
		chunk.queue_redraw()
	_low_detail_view.mark_layer_dirty(layer_id)


func _chunk_key(hex: Vector2i) -> Vector2i:
	var offset: Vector2i = HexCoordinates.axial_to_even_r(hex)
	return Vector2i(floori(float(offset.x) / chunk_size), floori(float(offset.y) / chunk_size))


func _rebuild_chunks() -> void:
	for chunk: TerrainChunk in _all_chunks():
		remove_child(chunk)
		chunk.free()
	_chunks.clear()
	_object_chunks.clear()
	if _map == null:
		return
	var grid: HexGrid = _map.grid
	# Ground chunks first, then object chunks: later children draw on top.
	for object_pass: bool in [false, true]:
		var chunks: Dictionary[Vector2i, TerrainChunk] = _object_chunks if object_pass else _chunks
		for cy: int in range(ceili(float(grid.height) / chunk_size)):
			for cx: int in range(ceili(float(grid.width) / chunk_size)):
				var rect := Rect2i(cx * chunk_size, cy * chunk_size, chunk_size, chunk_size)
				var chunk := TerrainChunk.new()
				chunk.name = "%s_%d_%d" % ["Objects" if object_pass else "Chunk", cx, cy]
				chunk.object_pass = object_pass
				chunk.setup(_map, _registry, rect)
				add_child(chunk)
				_apply_view(chunk)
				chunks[Vector2i(cx, cy)] = chunk


func _all_chunks() -> Array[TerrainChunk]:
	var result: Array[TerrainChunk] = []
	result.assign(_chunks.values() + _object_chunks.values())
	return result


func _apply_view(chunk: TerrainChunk) -> void:
	# Objects may reach up to a hex beyond their chunk (scale up to 2, plus offset).
	var reach: Vector2 = _map.layout.hex_size * (TerrainDefinition.MAX_SPRITE_SCALE + 1.0) if chunk.object_pass else Vector2.ZERO
	chunk.visible = not _low_detail and (not _has_view \
		or chunk.bounds.grow_individual(reach.x, reach.y, reach.x, reach.y).intersects(_view_rect))
