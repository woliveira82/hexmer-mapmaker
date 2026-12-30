class_name LayerPanel
extends PanelContainer
## Layer list: the map's layers top first, each with a visibility toggle, its name (click
## to make it active, double-click to rename) and a lock toggle; plus a name field and
## Add/Delete/Up/Down buttons. The list takes the panel's remaining height and scrolls. Emits requests; the main scene applies them to the
## [EditorController] and calls [method set_layers] back when the layers change.

## Emitted when the user clicks a layer to make it active.
signal layer_activated(layer_id: int)
## Emitted when a layer's visibility checkbox is toggled.
signal visibility_toggled(layer_id: int, is_visible: bool)
## Emitted when a layer's lock checkbox is toggled.
signal lock_toggled(layer_id: int, is_locked: bool)
## Emitted when the Add button is pressed.
signal add_requested
## Emitted when the Delete button is pressed, for the active layer.
signal delete_requested(layer_id: int)
## Emitted when Up/Down is pressed. [param new_index] is a stack index (0 = bottom).
signal move_requested(layer_id: int, new_index: int)
## Emitted when a new name is entered for the active layer.
signal rename_requested(layer_id: int, new_name: String)

## Width of the visibility and lock columns, shared by the header and every row.
const TOGGLE_COLUMN_WIDTH: float = 40.0

## Layer IDs bottom first, so the array index is the stack index.
var _layer_ids: Array[int] = []
var _layer_names: Dictionary[int, String] = {}
var _name_buttons: Dictionary[int, Button] = {}
var _active_layer_id: int = -1
var _name_group := ButtonGroup.new()
## Active layer (ID, stack index) last scrolled into view.
var _scrolled_to := Vector2i(-1, -1)

@onready var _scroll: ScrollContainer = %Scroll
@onready var _rows: VBoxContainer = %LayerRows
@onready var _name_edit: LineEdit = %NameEdit
@onready var _add_button: Button = %AddButton
@onready var _delete_button: Button = %DeleteButton
@onready var _up_button: Button = %UpButton
@onready var _down_button: Button = %DownButton


func _ready() -> void:
	%VisibleHeader.custom_minimum_size.x = TOGGLE_COLUMN_WIDTH
	%LockHeader.custom_minimum_size.x = TOGGLE_COLUMN_WIDTH
	_add_button.pressed.connect(add_requested.emit)
	_delete_button.pressed.connect(func() -> void: delete_requested.emit(_active_layer_id))
	_up_button.pressed.connect(_request_move.bind(1))
	_down_button.pressed.connect(_request_move.bind(-1))
	_name_edit.text_submitted.connect(_on_name_submitted)
	_name_edit.focus_exited.connect(_commit_name)
	_update_buttons()


## Rebuilds the list from [param layers] (bottom first, as [method MapData.get_layers]
## returns them) and marks [param active_layer_id] as active. Emits nothing.
func set_layers(layers: Array[MapLayer], active_layer_id: int) -> void:
	_layer_ids.clear()
	_layer_names.clear()
	_name_buttons.clear()
	# Rows may be rebuilt from inside one of their own signals, so free them deferred; hide
	# them meanwhile (kept in the tree so they are never orphaned).
	for row: Node in _rows.get_children():
		if not row.is_queued_for_deletion():
			(row as Control).hide()
			row.queue_free()
	for layer: MapLayer in layers:
		_layer_ids.append(layer.id)
		_layer_names[layer.id] = layer.name
	for i: int in range(layers.size() - 1, -1, -1):
		_rows.add_child(_make_row(layers[i]))
	_active_layer_id = -1
	set_active_layer(active_layer_id)


## Marks [param layer_id] as active and shows its name in the name field. Emits nothing.
func set_active_layer(layer_id: int) -> void:
	if layer_id != _active_layer_id or not _name_edit.has_focus():
		_name_edit.text = _layer_names.get(layer_id, "")
	_active_layer_id = layer_id
	# set_pressed_no_signal() doesn't release the other buttons in the group, so set them all.
	for id: int in _name_buttons:
		_name_buttons[id].set_pressed_no_signal(id == layer_id)
	_name_edit.editable = _layer_names.has(layer_id)
	_update_buttons()
	_scroll_to_active()


## Returns the layer IDs in display order (top first).
func get_shown_layer_ids() -> Array[int]:
	var result: Array[int] = _layer_ids.duplicate()
	result.reverse()
	return result


## Returns the ID of the layer shown as active.
func get_active_layer_id() -> int:
	return _active_layer_id


## Returns the row controls for [param layer_id] as [visible CheckBox, name Button,
## lock CheckBox] (for tests), or an empty array.
func get_row_controls(layer_id: int) -> Array[Control]:
	var result: Array[Control] = []
	if _name_buttons.has(layer_id):
		var row: Node = _name_buttons[layer_id].get_parent()
		for child: Node in row.get_children():
			result.append(child as Control)
	return result


## Returns whether the Add, Delete, Up and Down buttons are enabled, in that order.
func get_buttons_enabled() -> Array[bool]:
	return [not _add_button.disabled, not _delete_button.disabled, not _up_button.disabled, not _down_button.disabled]


## Starts renaming the active layer: focuses the name field with its text selected.
func begin_rename() -> void:
	if not _name_edit.editable:
		return
	_name_edit.grab_focus()
	_name_edit.select_all()


## Scrolls the active layer into view when another layer became active or it was moved, but
## not when the rows were only rebuilt (e.g. after hiding a layer).
func _scroll_to_active() -> void:
	var target := Vector2i(_active_layer_id, _layer_ids.find(_active_layer_id))
	if target == _scrolled_to or not is_inside_tree():
		return
	_scrolled_to = target
	# New rows get their place when the containers are laid out, at the end of the frame.
	await get_tree().process_frame
	if _name_buttons.has(_active_layer_id):
		_scroll.ensure_control_visible(_name_buttons[_active_layer_id])


func _make_row(layer: MapLayer) -> HBoxContainer:
	var row := HBoxContainer.new()
	var visible_box := CheckBox.new()
	visible_box.custom_minimum_size.x = TOGGLE_COLUMN_WIDTH
	visible_box.focus_mode = Control.FOCUS_NONE
	visible_box.button_pressed = layer.visible
	visible_box.tooltip_text = "Show or hide this layer"
	visible_box.toggled.connect(func(pressed: bool) -> void: visibility_toggled.emit(layer.id, pressed))
	row.add_child(visible_box)

	var name_button := Button.new()
	name_button.text = layer.name
	name_button.toggle_mode = true
	name_button.button_group = _name_group
	name_button.focus_mode = Control.FOCUS_NONE
	name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_button.clip_text = true
	name_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_button.tooltip_text = "%s\nClick to make active, double-click to rename" % layer.name
	name_button.pressed.connect(_on_name_button_pressed.bind(layer.id))
	name_button.gui_input.connect(_on_name_button_input.bind(layer.id))
	row.add_child(name_button)
	_name_buttons[layer.id] = name_button

	var lock_box := CheckBox.new()
	lock_box.custom_minimum_size.x = TOGGLE_COLUMN_WIDTH
	lock_box.focus_mode = Control.FOCUS_NONE
	lock_box.button_pressed = layer.locked
	lock_box.tooltip_text = "Lock this layer against painting and erasing"
	lock_box.toggled.connect(func(pressed: bool) -> void: lock_toggled.emit(layer.id, pressed))
	row.add_child(lock_box)
	return row


func _on_name_button_pressed(layer_id: int) -> void:
	_commit_name()
	layer_activated.emit(layer_id)


func _on_name_button_input(event: InputEvent, layer_id: int) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null and mouse.double_click and mouse.button_index == MOUSE_BUTTON_LEFT:
		layer_activated.emit(layer_id)
		begin_rename()


func _on_name_submitted(_text: String) -> void:
	_commit_name()
	_name_edit.release_focus()


## Requests a rename if the name field differs from the active layer's name; restores
## the field if it is blank.
func _commit_name() -> void:
	if not _layer_names.has(_active_layer_id):
		return
	var new_name: String = _name_edit.text.strip_edges()
	var old_name: String = _layer_names[_active_layer_id]
	if new_name.is_empty() or new_name == old_name:
		_name_edit.text = old_name
		return
	# Remember it now, so a second commit (Enter, then focus loss) doesn't repeat the request.
	_layer_names[_active_layer_id] = new_name
	rename_requested.emit(_active_layer_id, new_name)


func _request_move(direction: int) -> void:
	var index: int = _layer_ids.find(_active_layer_id)
	if index >= 0:
		move_requested.emit(_active_layer_id, index + direction)


func _update_buttons() -> void:
	var index: int = _layer_ids.find(_active_layer_id)
	_delete_button.disabled = index < 0 or _layer_ids.size() <= 1
	_up_button.disabled = index < 0 or index >= _layer_ids.size() - 1
	_down_button.disabled = index <= 0
