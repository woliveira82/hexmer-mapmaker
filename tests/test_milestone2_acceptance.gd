extends GutTest
## Milestone 2 acceptance, driven through the main scene: create a multi-sprite map, edit
## separate layers, and undo/redo every change back and forth to identical states.

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")

var _main: Node2D
var _controller: EditorController
var _map: MapData
var _palette: TerrainPalette
var _layers: LayerPanel


func before_each() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 24)
	_main.set("map_height", 20)
	add_child_autofree(_main)
	_controller = _main.get("_controller")
	_map = _main.get("_map")
	_palette = _main.get_node("UI/TerrainPalette")
	_layers = _main.get_node("UI/RightColumn/LayerPanel")
	_controller.rng.seed = 11


func _pos(col: int, row: int) -> Vector2:
	return _map.layout.hex_to_pixel(HexCoordinates.even_r_to_axial(Vector2i(col, row)))


func _drag(from: Vector2, to: Vector2) -> void:
	_controller.primary_pressed(from)
	_controller.primary_dragged(to)
	_controller.primary_released()


## Every layer's name, flags and cells, comparable with assert_eq.
func _snapshot() -> Array:
	var result: Array = []
	for layer: MapLayer in _map.get_layers():
		var cells: Dictionary = {}
		for hex: Vector2i in layer.used_hexes():
			var cell: MapCell = layer.get_cell(hex)
			cells[hex] = "%s:%d" % [cell.terrain_id, cell.variant]
		result.append([layer.id, layer.name, cells])
	return result


func _textures_drawn() -> Dictionary:
	var renderer: TerrainRenderer = _main.get_node("TerrainRenderer")
	var textures: Dictionary = {}
	for chunk: TerrainChunk in renderer.get_chunks():
		for batch: TerrainChunk.Batch in chunk.build_batches():
			if batch.texture != null:
				textures[batch.texture] = true
	return textures


func test_multi_sprite_map_with_separate_layers_and_full_undo_redo() -> void:
	var start: Array = _snapshot()
	var base: int = _map.get_layers()[0].id
	var objects: int = _map.get_layers()[2].id

	# Base layer: a water lake (paint stroke) and a desert region (selection + fill).
	_palette.terrain_selected.emit(&"water")
	_drag(_pos(2, 2), _pos(8, 2))
	_palette.tool_selected.emit(EditorController.Tool.SELECT)
	_drag(_pos(12, 10), _pos(18, 15))
	_palette.tool_selected.emit(EditorController.Tool.FILL)
	_palette.terrain_selected.emit(&"desert")
	_controller.primary_pressed(_pos(14, 12))
	_controller.primary_released()

	# Natural objects layer: forest, painted without touching the base layer.
	_layers.layer_activated.emit(objects)
	_palette.tool_selected.emit(EditorController.Tool.PAINT)
	_palette.terrain_selected.emit(&"forest")
	_drag(_pos(3, 6), _pos(9, 6))

	# A new layer on top with snow, then erase part of the forest.
	_layers.add_requested.emit()
	var peaks: int = _controller.active_layer_id
	_palette.terrain_selected.emit(&"snow")
	_drag(_pos(20, 1), _pos(20, 4))
	_layers.layer_activated.emit(objects)
	_palette.tool_selected.emit(EditorController.Tool.ERASE)
	_drag(_pos(3, 6), _pos(4, 6))

	var finished: Array = _snapshot()
	var desert: int = 0
	for hex: Vector2i in _map.get_layer(base).used_hexes():
		if _map.get_cell(base, hex).terrain_id == &"desert":
			desert += 1
	assert_eq(desert, 42, "fill stayed inside the 7 × 6 selection")
	assert_eq(_map.get_cell(base, HexCoordinates.even_r_to_axial(Vector2i(5, 6))).terrain_id, &"grassland",
		"forest painted on its own layer, base untouched")
	assert_eq(_map.get_layer(objects).cell_count(), 5, "7 forest hexes minus 2 erased")
	assert_eq(_map.get_layer(peaks).cell_count(), 4)
	assert_gt(_textures_drawn().size(), 4, "several sprite textures (and variants) on screen")

	# Hiding is view state; it must not disturb the edit history.
	_layers.visibility_toggled.emit(objects, false)
	_layers.visibility_toggled.emit(objects, true)

	var steps: int = 0
	while _controller.undo():
		steps += 1
	assert_eq(steps, 6, "paint, fill, paint, add layer, paint, erase: one step each")
	assert_eq(_snapshot(), start, "undo restores the starting map exactly")
	assert_eq(_layers.get_shown_layer_ids().size(), 6)
	while _controller.redo():
		pass
	assert_eq(_snapshot(), finished, "redo restores the finished map exactly")
	assert_eq(_layers.get_shown_layer_ids().size(), 7)
