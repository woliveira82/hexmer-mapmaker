extends GutTest
## Labels and markers in the editor: the Label tool, the annotation dialog, the renderer
## and the main scene wiring (click → dialog → undoable edit → saved file).

const MainScene: PackedScene = preload("res://scenes/main/main.tscn")
const SAVE_PATH: String = "user://test_annotation_tool.hexmer"

var _main: Node2D
var _controller: EditorController
var _dialog: AnnotationDialog


func before_each() -> void:
	_main = MainScene.instantiate()
	_main.set("map_width", 12)
	_main.set("map_height", 8)
	add_child_autofree(_main)
	_controller = _main.get("_controller")
	_dialog = _main.get_node("AnnotationDialog")


func after_each() -> void:
	for path: String in [SAVE_PATH, SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _map() -> MapData:
	return _controller.map


func _layer(index: int) -> MapLayer:
	return _map().get_layers()[index]


func _click(hex: Vector2i) -> void:
	_controller.primary_pressed(_controller.layout.hex_to_pixel(hex))
	_controller.primary_released()


# --- Controller -----------------------------------------------------------------------------

func test_label_tool_requests_the_active_layer() -> void:
	_controller.active_tool = EditorController.Tool.ANNOTATE
	_controller.active_layer_id = _layer(5).id
	watch_signals(_controller)
	_click(Vector2i(3, 2))
	assert_signal_emitted_with_parameters(_controller, "annotation_requested", [_layer(5).id, Vector2i(3, 2), null])


func test_label_tool_edits_an_existing_annotation_on_another_layer() -> void:
	var existing := MapAnnotation.new("Ford")
	_map().set_annotation(_layer(2).id, Vector2i(3, 2), existing)
	_controller.active_layer_id = _layer(0).id
	assert_eq(_controller.annotation_layer_at(Vector2i(3, 2)), _layer(2).id)
	_map().set_layer_locked(_layer(2).id, true)
	assert_eq(_controller.annotation_layer_at(Vector2i(3, 2)), _layer(0).id, "locked layers are skipped")


func test_label_tool_ignores_off_map_and_locked_active_layer() -> void:
	_controller.active_tool = EditorController.Tool.ANNOTATE
	watch_signals(_controller)
	assert_false(_controller.request_annotation(Vector2i(-20, 0)))
	_map().set_layer_locked(_controller.active_layer_id, true)
	assert_false(_controller.request_annotation(Vector2i(1, 1)))
	assert_signal_not_emitted(_controller, "annotation_requested")


func test_set_annotation_is_undoable_and_respects_lock() -> void:
	var layer_id: int = _layer(5).id
	assert_true(_controller.set_annotation(layer_id, Vector2i(1, 1), MapAnnotation.new("A")))
	assert_eq(_controller.undo_stack.undo_description(), "Add label")
	_controller.undo()
	assert_null(_map().get_annotation(layer_id, Vector2i(1, 1)))
	_map().set_layer_locked(layer_id, true)
	assert_false(_controller.set_annotation(layer_id, Vector2i(1, 1), MapAnnotation.new("A")))


# --- Dialog ---------------------------------------------------------------------------------

func test_click_opens_dialog_and_ok_adds_the_label() -> void:
	_controller.active_tool = EditorController.Tool.ANNOTATE
	_controller.active_layer_id = _layer(5).id
	_click(Vector2i(4, 3))
	assert_true(_dialog.visible)
	assert_eq(_dialog.title, "Add label")
	assert_false(_dialog.can_delete())
	_dialog.set_fields("Old Mill", MapAnnotation.Marker.STAR, Color.ORANGE, 150.0)
	_dialog.submit()
	var annotation: MapAnnotation = _map().get_annotation(_layer(5).id, Vector2i(4, 3))
	assert_eq(annotation.text, "Old Mill")
	assert_eq(annotation.marker, MapAnnotation.Marker.STAR)
	assert_eq(annotation.size, 1.5)
	assert_true((_main.get_node("ProjectFiles") as ProjectFiles).document.is_dirty)


func test_dialog_edits_and_deletes() -> void:
	_map().set_annotation(_layer(5).id, Vector2i(2, 2), MapAnnotation.new("Ford", MapAnnotation.Marker.CIRCLE))
	_controller.active_tool = EditorController.Tool.ANNOTATE
	_click(Vector2i(2, 2))
	assert_eq(_dialog.title, "Edit label")
	assert_true(_dialog.can_delete())
	assert_eq(_dialog.get_annotation().text, "Ford")
	assert_eq(_dialog.get_annotation().marker, MapAnnotation.Marker.CIRCLE)
	_dialog.delete()
	assert_false(_dialog.visible)
	assert_null(_map().get_annotation(_layer(5).id, Vector2i(2, 2)))
	_controller.undo()
	assert_eq(_map().get_annotation(_layer(5).id, Vector2i(2, 2)).text, "Ford")


func test_clearing_everything_removes_and_empty_new_adds_nothing() -> void:
	_controller.active_tool = EditorController.Tool.ANNOTATE
	_controller.active_layer_id = _layer(5).id
	_click(Vector2i(1, 1))
	_dialog.set_fields("  ", MapAnnotation.Marker.NONE, Color.WHITE, 100.0)
	_dialog.submit()
	assert_false(_controller.undo_stack.can_undo(), "nothing recorded")
	_map().set_annotation(_layer(5).id, Vector2i(1, 1), MapAnnotation.new("X"))
	_click(Vector2i(1, 1))
	_dialog.set_fields("", MapAnnotation.Marker.NONE, Color.WHITE, 100.0)
	_dialog.submit()
	assert_null(_map().get_annotation(_layer(5).id, Vector2i(1, 1)))


func test_new_labels_reuse_the_last_style() -> void:
	_controller.active_tool = EditorController.Tool.ANNOTATE
	_click(Vector2i(1, 1))
	_dialog.set_fields("A", MapAnnotation.Marker.DIAMOND, Color.RED, 200.0)
	_dialog.submit()
	_click(Vector2i(5, 5))
	var shown: MapAnnotation = _dialog.get_annotation()
	assert_eq(shown.text, "")
	assert_eq(shown.marker, MapAnnotation.Marker.DIAMOND)
	assert_eq(shown.color, Color.RED)
	assert_eq(shown.size, 2.0)


# --- Renderer and files ---------------------------------------------------------------------

func test_renderer_draws_visible_layers_in_view() -> void:
	var renderer: AnnotationRenderer = _main.get_node("AnnotationRenderer")
	_map().set_annotation(_layer(5).id, Vector2i(1, 1), MapAnnotation.new("A"))
	_map().set_annotation(_layer(0).id, Vector2i(2, 1), MapAnnotation.new("B", MapAnnotation.Marker.CROSS))
	var items: Array[AnnotationRenderer.Item] = renderer.get_items()
	assert_eq(items.size(), 2)
	assert_eq(items[0].annotation.text, "B", "bottom layer first")
	_map().set_layer_visible(_layer(0).id, false)
	assert_eq(renderer.get_items().size(), 1)
	var far := _map().layout.hex_to_pixel(Vector2i(1, 1)) + Vector2(5000, 5000)
	renderer.set_view(Rect2(far, Vector2(100, 100)), 1.0)
	assert_eq(renderer.get_items().size(), 0, "culled outside the view")


func test_palette_has_label_tool_with_shortcut() -> void:
	var palette: TerrainPalette = _main.get_node("UI/TerrainPalette")
	assert_string_contains(palette.get_tool_button(EditorController.Tool.ANNOTATE).tooltip_text, "Label (T)")
	palette.get_tool_button(EditorController.Tool.ANNOTATE).pressed.emit()
	assert_eq(_controller.active_tool, EditorController.Tool.ANNOTATE)


func test_labels_are_saved_and_reopened() -> void:
	_controller.set_annotation(_layer(5).id, Vector2i(3, 3), MapAnnotation.new("Capital", MapAnnotation.Marker.SQUARE))
	assert_eq(MapSerializer.save_file(SAVE_PATH, _map(), {}), "")
	var result := MapSerializer.load_file(SAVE_PATH)
	assert_true(result.ok(), result.error)
	_main.call("open_map", result.map, SAVE_PATH, result.editor_state, result.terrain_ids)
	assert_eq(_controller.map.get_annotation(_layer(5).id, Vector2i(3, 3)).text, "Capital")
	assert_eq((_main.get_node("AnnotationRenderer") as AnnotationRenderer).get_items().size(), 1)
