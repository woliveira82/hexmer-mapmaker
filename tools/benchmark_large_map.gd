extends SceneTree
## Headless timings for large-map edits. Run:
## godot --headless --path . -s res://tools/benchmark_large_map.gd
## Prints milliseconds per operation for each map size; compare runs before/after a change.

const SIZES: Array[int] = [300, 1000]


func _init() -> void:
	for n: int in SIZES:
		_run(n)
	quit()


func _run(n: int) -> void:
	var registry := TerrainRegistry.create_starter()
	var t: int = Time.get_ticks_msec()
	var map := MapData.create_default(HexGrid.new(n, n), HexLayout.new())
	var base: int = map.get_layers()[0].id
	map.fill_layer(base, MapCell.new(&"grassland"))
	var create_ms: int = Time.get_ticks_msec() - t

	t = Time.get_ticks_msec()
	var renderer := TerrainRenderer.new()
	renderer.set_map(map, registry)
	var grid_renderer := HexMapRenderer.new()
	grid_renderer.set_map(map.grid, map.layout)
	var renderers_ms: int = Time.get_ticks_msec() - t
	var controller := EditorController.new(map, registry)
	var far_corner: Vector2i = HexCoordinates.even_r_to_axial(Vector2i(n - 1, n - 1))

	controller.active_terrain = &"water"
	t = Time.get_ticks_msec()
	controller.fill_at(Vector2i.ZERO)
	var fill_ms: int = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	controller.undo()
	var undo_ms: int = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	controller.redo()
	var redo_ms: int = Time.get_ticks_msec() - t

	t = Time.get_ticks_msec()
	controller.select_rect(Vector2i.ZERO, far_corner, HexSelection.Mode.REPLACE)
	var select_ms: int = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	var outline: PackedVector2Array = controller.selection.outline(map.layout)
	var outline_ms: int = Time.get_ticks_msec() - t
	controller.active_terrain = &"desert"
	t = Time.get_ticks_msec()
	controller.fill_at(Vector2i(1, 1))
	var fill_selected_ms: int = Time.get_ticks_msec() - t

	print("%d x %d: create+fill_layer %d | renderer setup %d | fill %d | undo %d | redo %d | select all %d | outline %d (%d segs) | fill in selection %d  (ms)" % [
		n, n, create_ms, renderers_ms, fill_ms, undo_ms, redo_ms, select_ms, outline_ms, outline.size() / 2, fill_selected_ms,
	])
	renderer.free()
	grid_renderer.free()
