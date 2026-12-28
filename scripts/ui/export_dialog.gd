class_name ExportDialog
extends ConfirmationDialog
## "Export PNG" options: scale, grid lines, labels and markers, background colour or transparency, with the
## resulting image size. "Export…" asks for a file name and renders the visible layers with
## [MapImageRenderer]. Reports the outcome through [signal export_finished].

## Emitted after an export attempt: [param error] is empty on success.
signal export_finished(path: String, size: Vector2i, error: String)

const MIN_SCALE_PERCENT: float = 1.0
const MAX_SCALE_PERCENT: float = 800.0
const FILE_FILTER: String = "*.png ; PNG images"
const FILE_DIALOG_SIZE: Vector2i = Vector2i(720, 480)
const BACKGROUND_SETTING: String = "rendering/environment/defaults/default_clear_color"
const ERROR_COLOR: Color = Color(1.0, 0.45, 0.4)

var _map: MapData
var _registry: TerrainRegistry
var _scale_spin: SpinBox
var _hex_label: Label
var _grid_check: CheckBox
var _annotations_check: CheckBox
var _transparent_check: CheckBox
var _background_picker: ColorPickerButton
var _size_label: Label
var _file_dialog: FileDialog
var _busy_dialog: AcceptDialog
var _has_custom_scale: bool = false
var _has_export_dir: bool = false


func _ready() -> void:
	title = "Export PNG"
	ok_button_text = "Export…"
	var grid := GridContainer.new()
	grid.columns = 2
	add_child(grid)

	_scale_spin = SpinBox.new()
	_scale_spin.min_value = MIN_SCALE_PERCENT
	_scale_spin.max_value = MAX_SCALE_PERCENT
	_scale_spin.step = 1.0
	_scale_spin.suffix = "%"
	_scale_spin.value = 100.0
	_scale_spin.value_changed.connect(func(_value: float) -> void:
		_has_custom_scale = true
		_update_size())
	_add_row(grid, "Scale", _scale_spin)
	_hex_label = Label.new()
	_add_row(grid, "Hex width", _hex_label)

	_grid_check = CheckBox.new()
	_grid_check.text = "Draw grid lines"
	_add_row(grid, "Grid", _grid_check)

	_annotations_check = CheckBox.new()
	_annotations_check.text = "Draw labels and markers"
	_annotations_check.button_pressed = true
	_add_row(grid, "Labels", _annotations_check)

	_transparent_check = CheckBox.new()
	_transparent_check.text = "Transparent"
	_transparent_check.toggled.connect(func(on: bool) -> void: _background_picker.disabled = on)
	_add_row(grid, "Background", _transparent_check)
	_background_picker = ColorPickerButton.new()
	_background_picker.color = ProjectSettings.get_setting(BACKGROUND_SETTING, Color.BLACK)
	_background_picker.edit_alpha = false
	_background_picker.custom_minimum_size = Vector2(0, _scale_spin.get_combined_minimum_size().y)
	_add_row(grid, "Colour", _background_picker)

	_size_label = Label.new()
	_add_row(grid, "Image size", _size_label)

	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.title = "Export PNG"
	_file_dialog.filters = PackedStringArray([FILE_FILTER])
	_file_dialog.use_native_dialog = true
	_file_dialog.file_selected.connect(_on_file_selected)

	_busy_dialog = AcceptDialog.new()
	_busy_dialog.title = "Export PNG"
	_busy_dialog.dialog_text = "Exporting…"
	_busy_dialog.get_ok_button().visible = false
	# Siblings, not children: they open after this dialog has closed. Deferred because the
	# parent is still adding its children.
	for dialog: Window in [_file_dialog, _busy_dialog]:
		get_parent().add_child.call_deferred(dialog)

	confirmed.connect(_ask_for_file)


## Shows the options for [param map]. [param file_name] is the suggested PNG name. The
## scale starts at 100 % (or the largest allowed) until the user changes it.
func open_for(map: MapData, registry: TerrainRegistry, file_name: String) -> void:
	_map = map
	_registry = registry
	if not _has_custom_scale:
		_scale_spin.set_value_no_signal(minf(100.0, floorf(MapImageRenderer.max_scale(map) * 100.0)))
	_scale_spin.set_value_no_signal(clampf(_scale_spin.value, MIN_SCALE_PERCENT, _max_percent()))
	if not _has_export_dir:
		# The first export of a session starts in the maps folder; later ones where the last went.
		var start: String = ProjectFiles.maps_dir()
		if not start.is_empty():
			_file_dialog.current_dir = start
		_has_export_dir = true
	_file_dialog.current_file = file_name
	_update_size()
	popup_centered()


## Returns the renderer settings for the current options.
func get_settings() -> MapImageRenderer.Settings:
	var settings := MapImageRenderer.Settings.new()
	settings.scale = _scale_spin.value / 100.0
	settings.show_grid = _grid_check.button_pressed
	settings.show_annotations = _annotations_check.button_pressed
	settings.background = Color.TRANSPARENT if _transparent_check.button_pressed else _background_picker.color
	return settings


## Sets the options (for callers and tests). [param percent] is the scale in percent.
func set_options(percent: float, show_grid: bool, transparent: bool, show_annotations: bool = true) -> void:
	_scale_spin.value = percent
	_grid_check.button_pressed = show_grid
	_annotations_check.button_pressed = show_annotations
	_transparent_check.button_pressed = transparent
	_update_size()


## Returns the file dialog that picks the PNG path (for tests).
func get_file_dialog() -> FileDialog:
	return _file_dialog


## Returns the image size the current options give.
func get_output_size() -> Vector2i:
	return MapImageRenderer.output_size(_map, get_settings()) if _map != null else Vector2i.ZERO


## Renders and writes the PNG to [param path] (adding ".png" if missing), then emits
## [signal export_finished]. Closes the options first. Returns "" or an error message.
func export_to(path: String) -> String:
	hide()
	if path.get_extension().to_lower() != "png":
		path += ".png"
	var settings: MapImageRenderer.Settings = get_settings()
	var error: String = MapImageRenderer.new().export_png(_map, _registry, settings, path)
	export_finished.emit(path, MapImageRenderer.output_size(_map, settings), error)
	return error


func _add_row(grid: GridContainer, label_text: String, control: Control) -> void:
	var label := Label.new()
	label.text = label_text
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


func _max_percent() -> float:
	return clampf(floorf(MapImageRenderer.max_scale(_map) * 100.0), MIN_SCALE_PERCENT, MAX_SCALE_PERCENT)


func _update_size() -> void:
	if _map == null:
		return
	var size: Vector2i = get_output_size()
	var allowed: bool = MapImageRenderer.is_size_allowed(size)
	var hex_width: float = _map.layout.hexes_bounds([Vector2i.ZERO]).size.x * _scale_spin.value / 100.0
	_hex_label.text = "≈ %d px" % roundi(hex_width)
	if allowed:
		_size_label.text = "%d × %d px" % [size.x, size.y]
		_size_label.remove_theme_color_override("font_color")
	else:
		_size_label.text = "%d × %d px: too large (at most %d %%)" % [size.x, size.y, roundi(_max_percent())]
		_size_label.add_theme_color_override("font_color", ERROR_COLOR)
	get_ok_button().disabled = not allowed


func _ask_for_file() -> void:
	_file_dialog.popup_centered(FILE_DIALOG_SIZE)


func _on_file_selected(path: String) -> void:
	# Let the "Exporting…" notice draw before the (blocking) render starts.
	_busy_dialog.popup_centered()
	await get_tree().process_frame
	await get_tree().process_frame
	export_to(path)
	_busy_dialog.hide()


func _exit_tree() -> void:
	# Free the sibling dialogs only if their deferred add never happened (no parent); once
	# added, the parent frees them, and freeing them here while it is tearing down crashes.
	for dialog: Window in [_file_dialog, _busy_dialog]:
		if is_instance_valid(dialog) and dialog.get_parent() == null:
			dialog.free()
