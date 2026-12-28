class_name AnnotationDialog
extends ConfirmationDialog
## Edits the label and marker on one hex: text, marker shape, colour and size. OK (or Enter
## in the text field) submits it; Delete removes an existing one. Emits
## [signal annotation_submitted]; the main scene applies it through the [EditorController].
## New annotations start with the marker, colour and size used last.

## Emitted when the user confirms or deletes: [param annotation] is null to remove it.
signal annotation_submitted(layer_id: int, hex: Vector2i, annotation: MapAnnotation)

const DELETE_ACTION: StringName = &"delete"
const MIN_SIZE_PERCENT: float = MapAnnotation.MIN_SIZE * 100.0
const MAX_SIZE_PERCENT: float = MapAnnotation.MAX_SIZE * 100.0
const SIZE_STEP_PERCENT: float = 5.0
const TEXT_FIELD_MIN_WIDTH: float = 280.0

var _layer_id: int = -1
var _hex: Vector2i
var _has_current: bool = false
var _place_label: Label
var _text_edit: LineEdit
var _marker_option: OptionButton
var _color_picker: ColorPickerButton
var _size_spin: SpinBox
var _delete_button: Button
## Marker, colour and size of the last submitted annotation, for new ones.
var _last_style: MapAnnotation = MapAnnotation.new("")


func _ready() -> void:
	ok_button_text = "OK"
	var grid := GridContainer.new()
	grid.columns = 2
	add_child(grid)

	_place_label = Label.new()
	_add_row(grid, "Place", _place_label)

	_text_edit = LineEdit.new()
	_text_edit.max_length = MapAnnotation.MAX_TEXT_LENGTH
	_text_edit.placeholder_text = "Label text (optional with a marker)"
	_text_edit.custom_minimum_size.x = TEXT_FIELD_MIN_WIDTH
	register_text_enter(_text_edit)
	_add_row(grid, "Text", _text_edit)

	_marker_option = OptionButton.new()
	for marker: MapAnnotation.Marker in MapAnnotation.MARKER_NAMES:
		_marker_option.add_item(MapAnnotation.MARKER_NAMES[marker].capitalize(), marker)
	_add_row(grid, "Marker", _marker_option)

	_color_picker = ColorPickerButton.new()
	_color_picker.custom_minimum_size.y = _text_edit.get_combined_minimum_size().y
	_add_row(grid, "Colour", _color_picker)

	_size_spin = SpinBox.new()
	_size_spin.min_value = MIN_SIZE_PERCENT
	_size_spin.max_value = MAX_SIZE_PERCENT
	_size_spin.step = SIZE_STEP_PERCENT
	_size_spin.suffix = "%"
	_add_row(grid, "Size", _size_spin)

	_delete_button = add_button("Delete", true, DELETE_ACTION)
	custom_action.connect(_on_custom_action)
	confirmed.connect(_on_confirmed)


## Opens the dialog for the annotation at [param hex] on layer [param layer_id] (named
## [param layer_name]); [param current] is null for a new one.
func open_for(layer_id: int, hex: Vector2i, current: MapAnnotation, layer_name: String) -> void:
	_layer_id = layer_id
	_hex = hex
	_has_current = current != null
	title = "Edit label" if _has_current else "Add label"
	_place_label.text = "Hex (%d, %d) on \"%s\"" % [hex.x, hex.y, layer_name]
	var shown: MapAnnotation = current if _has_current else _last_style
	_text_edit.text = current.text if _has_current else ""
	_marker_option.select(_marker_option.get_item_index(shown.marker))
	_color_picker.color = shown.color
	_size_spin.value = shown.size * 100.0
	_delete_button.visible = _has_current
	popup_centered()
	_text_edit.grab_focus.call_deferred()
	_text_edit.select_all.call_deferred()


## Fills in the fields (for callers and tests).
func set_fields(text: String, marker: MapAnnotation.Marker, color: Color, size_percent: float) -> void:
	_text_edit.text = text
	_marker_option.select(_marker_option.get_item_index(marker))
	_color_picker.color = color
	_size_spin.value = size_percent


## Returns the annotation the fields describe (possibly empty).
func get_annotation() -> MapAnnotation:
	return MapAnnotation.new(
		_text_edit.text,
		_marker_option.get_selected_id() as MapAnnotation.Marker,
		_color_picker.color,
		_size_spin.value / 100.0)


## Returns true if the Delete button is shown (editing an existing annotation).
func can_delete() -> bool:
	return _delete_button.visible


## Acts as if OK was pressed.
func submit() -> void:
	_on_confirmed()
	hide()


## Acts as if Delete was pressed.
func delete() -> void:
	_on_custom_action(DELETE_ACTION)


func _on_confirmed() -> void:
	var annotation: MapAnnotation = get_annotation()
	if annotation.is_empty():
		# Nothing to show: removes an existing annotation, adds nothing.
		if _has_current:
			annotation_submitted.emit(_layer_id, _hex, null)
		return
	_last_style = MapAnnotation.new("", annotation.marker, annotation.color, annotation.size)
	annotation_submitted.emit(_layer_id, _hex, annotation)


func _on_custom_action(action: StringName) -> void:
	if action != DELETE_ACTION:
		return
	hide()
	annotation_submitted.emit(_layer_id, _hex, null)


func _add_row(grid: GridContainer, label_text: String, control: Control) -> void:
	var label := Label.new()
	label.text = label_text
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)
