extends GutTest

const PanelScene: PackedScene = preload("res://scenes/editor/layer_panel.tscn")

var _panel: LayerPanel
var _map: MapData


func before_each() -> void:
	_panel = PanelScene.instantiate()
	add_child_autofree(_panel)
	_map = MapData.create_default(HexGrid.new(4, 4), HexLayout.new())


func _ids_top_first() -> Array[int]:
	var result: Array[int] = []
	for layer: MapLayer in _map.get_layers():
		result.push_front(layer.id)
	return result


func _id(index: int) -> int:
	return _map.get_layers()[index].id


func test_lists_layers_top_first_with_flags() -> void:
	_map.set_layer_visible(_id(1), false)
	_map.set_layer_locked(_id(2), true)
	_panel.set_layers(_map.get_layers(), _id(0))
	assert_eq(_panel.get_shown_layer_ids(), _ids_top_first())
	var hidden: Array[Control] = _panel.get_row_controls(_id(1))
	assert_false((hidden[0] as CheckBox).button_pressed)
	assert_eq((hidden[1] as Button).text, "Terrain details")
	var locked: Array[Control] = _panel.get_row_controls(_id(2))
	assert_true((locked[2] as CheckBox).button_pressed)


func test_active_layer_is_pressed_and_named() -> void:
	watch_signals(_panel)
	_panel.set_layers(_map.get_layers(), _id(3))
	assert_true((_panel.get_row_controls(_id(3))[1] as Button).button_pressed)
	assert_false((_panel.get_row_controls(_id(0))[1] as Button).button_pressed)
	assert_eq((_panel.get_node("%NameEdit") as LineEdit).text, "Infrastructure")
	_panel.set_active_layer(_id(0))
	assert_false((_panel.get_row_controls(_id(3))[1] as Button).button_pressed)
	assert_eq(_panel.get_active_layer_id(), _id(0))
	assert_signal_not_emitted(_panel, "layer_activated")


func test_row_controls_emit_requests() -> void:
	_panel.set_layers(_map.get_layers(), _id(0))
	watch_signals(_panel)
	var row: Array[Control] = _panel.get_row_controls(_id(2))
	(row[1] as Button).pressed.emit()
	assert_signal_emitted_with_parameters(_panel, "layer_activated", [_id(2)])
	(row[0] as CheckBox).toggled.emit(false)
	assert_signal_emitted_with_parameters(_panel, "visibility_toggled", [_id(2), false])
	(row[2] as CheckBox).toggled.emit(true)
	assert_signal_emitted_with_parameters(_panel, "lock_toggled", [_id(2), true])


func test_buttons_follow_active_position() -> void:
	_panel.set_layers(_map.get_layers(), _id(0))
	assert_eq(_panel.get_buttons_enabled(), [true, true, true, false] as Array[bool], "bottom: no Down")
	_panel.set_active_layer(_id(5))
	assert_eq(_panel.get_buttons_enabled(), [true, true, false, true] as Array[bool], "top: no Up")
	var single: Array[MapLayer] = [_map.get_layers()[0]]
	_panel.set_layers(single, single[0].id)
	assert_eq(_panel.get_buttons_enabled(), [true, false, false, false] as Array[bool], "last layer can't go")


func test_action_buttons_emit() -> void:
	_panel.set_layers(_map.get_layers(), _id(2))
	watch_signals(_panel)
	(_panel.get_node("%AddButton") as Button).pressed.emit()
	(_panel.get_node("%DeleteButton") as Button).pressed.emit()
	(_panel.get_node("%UpButton") as Button).pressed.emit()
	(_panel.get_node("%DownButton") as Button).pressed.emit()
	assert_signal_emitted(_panel, "add_requested")
	assert_signal_emitted_with_parameters(_panel, "delete_requested", [_id(2)])
	assert_signal_emitted_with_parameters(_panel, "move_requested", [_id(2), 3], 0)
	assert_signal_emitted_with_parameters(_panel, "move_requested", [_id(2), 1], 1)


func test_name_field_requests_rename_once() -> void:
	_panel.set_layers(_map.get_layers(), _id(1))
	watch_signals(_panel)
	var edit: LineEdit = _panel.get_node("%NameEdit")
	edit.text = "  Details  "
	edit.text_submitted.emit(edit.text)
	edit.focus_exited.emit()
	assert_signal_emit_count(_panel, "rename_requested", 1)
	assert_signal_emitted_with_parameters(_panel, "rename_requested", [_id(1), "Details"])


func test_blank_name_is_restored() -> void:
	_panel.set_layers(_map.get_layers(), _id(1))
	watch_signals(_panel)
	var edit: LineEdit = _panel.get_node("%NameEdit")
	edit.text = "   "
	edit.text_submitted.emit(edit.text)
	assert_signal_not_emitted(_panel, "rename_requested")
	assert_eq(edit.text, "Terrain details")
