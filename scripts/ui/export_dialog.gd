class_name ExportDialog
extends ConfirmationDialog
## "Export PNG" options: scale, grid lines, labels and markers, background colour or transparency, with the
## resulting image size. "Export…" asks for a file name and renders the visible layers with
## [MapImageRenderer] on a worker thread, behind a [ProgressDialog] with a Cancel button.
## Reports the outcome through [signal export_finished] or [signal export_cancelled].

## Emitted after an export attempt: [param error] is empty on success.
signal export_finished(path: String, size: Vector2i, error: String)
## Emitted instead of [signal export_finished] when the user cancelled; no file was written.
signal export_cancelled

const MIN_SCALE_PERCENT: float = 1.0
const MAX_SCALE_PERCENT: float = 800.0
const FILE_FILTER: String = "*.png ; PNG images"
const FILE_DIALOG_SIZE: Vector2i = Vector2i(720, 480)
const BACKGROUND_SETTING: String = "rendering/environment/defaults/default_clear_color"
const LARGE_IMAGE_NOTE: String = "Very large: many programs can't open it."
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
var _progress_dialog: ProgressDialog
var _thread: Thread
var _renderer: MapImageRenderer
var _export_path: String
var _export_size: Vector2i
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
	_file_dialog.file_selected.connect(export_to)

	_progress_dialog = ProgressDialog.new()
	_progress_dialog.cancel_requested.connect(cancel_export)
	# Siblings, not children: they open after this dialog has closed. Deferred because the
	# parent is still adding its children.
	for dialog: Window in [_file_dialog, _progress_dialog]:
		get_parent().add_child.call_deferred(dialog)

	confirmed.connect(_ask_for_file)
	set_process(false)


## Shows the options for [param map]. [param file_name] is the suggested PNG name. The
## scale starts at 100 % (or the largest that most programs can open) until the user changes it.
func open_for(map: MapData, registry: TerrainRegistry, file_name: String) -> void:
	_map = map
	_registry = registry
	if not _has_custom_scale:
		_scale_spin.set_value_no_signal(minf(100.0, floorf(MapImageRenderer.max_image_scale(map) * 100.0)))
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


## Closes the options and starts writing the PNG to [param path] (adding ".png" if missing)
## in the background; ends with [signal export_finished] or [signal export_cancelled].
## Ignored while an export is running.
func export_to(path: String) -> void:
	if is_exporting():
		return
	hide()
	_export_path = path if path.get_extension().to_lower() == "png" else path + ".png"
	var settings: MapImageRenderer.Settings = get_settings()
	_export_size = MapImageRenderer.output_size(_map, settings)
	_renderer = MapImageRenderer.new()
	if not _renderer.prepare(_map, _registry, settings):
		export_finished.emit(_export_path, _export_size, _renderer.last_error)
		return
	_thread = Thread.new()
	var error: Error = _thread.start(_renderer.write_png.bind(_export_path))
	if error != OK:
		_thread = null
		export_finished.emit(_export_path, _export_size, "Could not start the export: %s" % error_string(error))
		return
	_progress_dialog.open("Export PNG", "Exporting…")
	set_process(true)


## Returns true while an export runs in the background.
func is_exporting() -> bool:
	return _thread != null


## Asks the running export to stop; [signal export_cancelled] follows when it has.
func cancel_export() -> void:
	if is_exporting():
		_renderer.cancel()


## Returns the progress window (for tests).
func get_progress_dialog() -> ProgressDialog:
	return _progress_dialog


func _process(_delta: float) -> void:
	if not is_exporting():
		return
	if _thread.is_alive():
		_progress_dialog.show_progress(_renderer.progress())
		return
	var error: String = _thread.wait_to_finish()
	_thread = null
	set_process(false)
	_progress_dialog.close()
	if error.is_empty() and _renderer.is_cancelled():
		export_cancelled.emit()
	else:
		export_finished.emit(_export_path, _export_size, error)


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
		if not MapImageRenderer.is_image_size(size):
			_size_label.text += "\n" + LARGE_IMAGE_NOTE
		_size_label.remove_theme_color_override("font_color")
	else:
		_size_label.text = "%d × %d px: too large (at most %d %%)" % [size.x, size.y, roundi(_max_percent())]
		_size_label.add_theme_color_override("font_color", ERROR_COLOR)
	get_ok_button().disabled = not allowed


func _ask_for_file() -> void:
	_file_dialog.popup_centered(FILE_DIALOG_SIZE)


func _exit_tree() -> void:
	# A thread must be joined before it is freed; cancelling keeps the wait short.
	if is_exporting():
		_renderer.cancel()
		_thread.wait_to_finish()
		_thread = null
	# Free the sibling dialogs only if their deferred add never happened (no parent); once
	# added, the parent frees them, and freeing them here while it is tearing down crashes.
	for dialog: Window in [_file_dialog, _progress_dialog]:
		if is_instance_valid(dialog) and dialog.get_parent() == null:
			dialog.free()
