class_name GenerateDialog
extends ConfirmationDialog
## "Generate map": seed, generator settings, Keep manual edits / Replace everything, and a
## preview of exactly what Apply will write (one pixel per hex, terrain colours). Apply is
## enabled once the preview matches the settings; it emits [signal apply_requested] with a
## [GenerateCommand] for the caller to run as one undo step. Small maps preview
## automatically as settings change; large ones use the Preview button, which turns into Stop
## while generating. The work runs on a worker thread ([GenerationJob]), one at a time:
## changing a setting or closing the dialog cancels it.

## Emitted when the user applies the previewed generation.
signal apply_requested(command: GenerateCommand)

## Maps with at most this many hexes preview automatically while settings change.
const AUTO_PREVIEW_MAX_HEXES: int = 100_000
## Seconds after the last change before an automatic preview.
const AUTO_PREVIEW_DELAY: float = 0.25
## Largest preview image size, in pixels.
const PREVIEW_SIZE: Vector2i = Vector2i(360, 270)
const ERROR_COLOR: Color = Color(1.0, 0.45, 0.4)
const MODE_LABELS: Dictionary[GenerateCommand.Mode, String] = {
	GenerateCommand.Mode.KEEP_EDITS: "Keep manual edits",
	GenerateCommand.Mode.REPLACE: "Replace everything",
}
## Setting controls: [GenerationSettings] key, label, minimum and maximum shown value,
## shown value per setting unit (100 = percent), suffix.
const FIELDS: Array[Array] = [
	["land_ratio", "Land", 0, 100, 100.0, "%"],
	["continent_count", "Continents", 0, GenerationSettings.MAX_CONTINENTS, 1.0, ""],
	["continent_size", "Continent size", 0, 100, 100.0, "%"],
	["mountain_density", "Mountains", 0, 100, 100.0, "%"],
	["forest_density", "Forests", 0, 100, 100.0, "%"],
	["river_frequency", "Rivers", 0, 100, 100.0, "%"],
	["lake_frequency", "Lakes", 0, 100, 100.0, "%"],
	["smoothness", "Smoothness", 0, 100, 100.0, "%"],
	["temperature_bias", "Temperature", -100, 100, 100.0, "%"],
	["moisture_bias", "Moisture", -100, 100, 100.0, "%"],
	["variation", "Variation", 0, 100, 100.0, "%"],
]

var _map: MapData
var _terrains: TerrainRegistry
var _biomes: BiomeRegistry
var _seed_rng := RandomNumberGenerator.new()

var _seed_edit: LineEdit
var _spins: Dictionary[String, SpinBox] = {}
var _mode_option: OptionButton
var _size_label: Label
var _preview_rect: TextureRect
var _summary_label: Label
var _preview_button: Button
var _progress_bar: ProgressBar
var _auto_timer: Timer

var _thread: Thread
var _job: GenerationJob
## Start again with the current settings when the running (cancelled) job has stopped.
var _restart: bool = false
## The dialog was reopened: the running job's results must not be reused.
var _is_job_stale: bool = false

## Last generated result and the settings it was made with.
var _result: GenerationResult
var _result_settings: Dictionary = {}
## Command built from [member _result] for the current mode; null when out of date.
var _command: GenerateCommand
## Cached regeneration of the map's previous generation (for Keep manual edits).
var _previous: GenerationResult
var _previous_key: Dictionary = {}
var _has_previous: bool = false


func _ready() -> void:
	title = "Generate map"
	ok_button_text = "Apply"
	_seed_rng.randomize()
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	add_child(columns)

	var grid := GridContainer.new()
	grid.columns = 2
	columns.add_child(grid)
	_size_label = Label.new()
	_size_label.tooltip_text = "Change the map size in Map settings."
	_size_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_add_row(grid, "Map size", _size_label)

	var seed_row := HBoxContainer.new()
	_seed_edit = LineEdit.new()
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.tooltip_text = "Same seed and settings always give the same map."
	_seed_edit.text_changed.connect(func(_text: String) -> void: _on_settings_changed())
	seed_row.add_child(_seed_edit)
	var random_button := Button.new()
	random_button.text = "Random"
	random_button.tooltip_text = "Pick a new random seed."
	random_button.pressed.connect(randomize_seed)
	seed_row.add_child(random_button)
	_add_row(grid, "Seed", seed_row)

	for field: Array in FIELDS:
		var spin := SpinBox.new()
		spin.min_value = field[2]
		spin.max_value = field[3]
		spin.step = 1.0
		spin.suffix = field[5]
		spin.value_changed.connect(func(_value: float) -> void: _on_settings_changed())
		_spins[field[0]] = spin
		_add_row(grid, field[1], spin)

	_mode_option = OptionButton.new()
	for mode: GenerateCommand.Mode in MODE_LABELS:
		_mode_option.add_item(MODE_LABELS[mode], mode)
	_mode_option.tooltip_text = "Keep manual edits: hexes you changed since the last generation stay as they are.\nReplace everything: overwrite the base terrain, terrain details and natural objects layers."
	_mode_option.item_selected.connect(func(_index: int) -> void: _on_mode_changed())
	_add_row(grid, "Existing map", _mode_option)

	var preview_column := VBoxContainer.new()
	columns.add_child(preview_column)
	_preview_rect = TextureRect.new()
	_preview_rect.custom_minimum_size = PREVIEW_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview_column.add_child(_preview_rect)
	_summary_label = Label.new()
	_summary_label.custom_minimum_size = Vector2(PREVIEW_SIZE.x, 0)
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_column.add_child(_summary_label)
	_progress_bar = ProgressBar.new()
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.0
	_progress_bar.visible = false
	preview_column.add_child(_progress_bar)

	_preview_button = add_button("Preview", false, "preview")
	_preview_button.tooltip_text = "Generate the map with these settings and show it here."
	custom_action.connect(_on_custom_action)
	_auto_timer = Timer.new()
	_auto_timer.one_shot = true
	_auto_timer.wait_time = AUTO_PREVIEW_DELAY
	_auto_timer.timeout.connect(update_preview)
	add_child(_auto_timer)
	confirmed.connect(_on_confirmed)
	visibility_changed.connect(_on_visibility_changed)
	set_process(false)
	set_settings(GenerationSettings.new())
	randomize_seed()


## Shows the dialog for [param map]. Starts from the map's last generation settings if it
## has any (otherwise keeps the dialog's current values).
func open_for(map: MapData, terrains: TerrainRegistry, biomes: BiomeRegistry) -> void:
	if map != _map or map.generation != _previous_key:
		_has_previous = false
		_previous = null
	if is_generating():
		_job.progress.cancel()
		_is_job_stale = true
	_map = map
	_terrains = terrains
	_biomes = biomes
	_result = null
	_result_settings = {}
	_size_label.text = "%d × %d hexes" % [map.grid.width, map.grid.height]
	if not map.generation.is_empty():
		var saved := GenerationSettings.new()
		saved.apply_dict(map.generation)
		set_settings(saved)
	else:
		_on_settings_changed()
	popup_centered()


## Returns the settings shown in the dialog, or null if the seed is not a valid integer.
func get_settings() -> GenerationSettings:
	var text: String = _seed_edit.text.strip_edges()
	if not text.is_valid_int():
		return null
	var settings := GenerationSettings.new()
	settings.map_seed = text.to_int()
	for field: Array in FIELDS:
		var value: float = _spins[field[0]].value / field[4]
		settings.set(field[0], int(value) if field[0] == "continent_count" else value)
	settings.clamp_values()
	return settings


## Shows [param settings] in the controls.
func set_settings(settings: GenerationSettings) -> void:
	_seed_edit.text = str(settings.map_seed)
	for field: Array in FIELDS:
		_spins[field[0]].set_value_no_signal(roundf(float(settings.get(field[0])) * field[4]))
	_on_settings_changed()


## Sets a new random seed.
func randomize_seed() -> void:
	# 63 random bits: always a positive int64.
	_seed_edit.text = str(((_seed_rng.randi() & 0x7FFFFFFF) << 32) | _seed_rng.randi())
	_on_settings_changed()


## Returns the chosen [enum GenerateCommand.Mode].
func get_apply_mode() -> GenerateCommand.Mode:
	return _mode_option.get_selected_id() as GenerateCommand.Mode


## Chooses [param mode].
func set_apply_mode(mode: GenerateCommand.Mode) -> void:
	_mode_option.select(_mode_option.get_item_index(mode))
	_on_mode_changed()


## Starts generating (if the settings changed since the last preview) and previewing in the
## background; [method get_command] is set when it is done. A preview already running is
## cancelled and replaced. Returns false if the settings are invalid or there is no map.
func update_preview() -> bool:
	_auto_timer.stop()
	var settings: GenerationSettings = get_settings()
	if settings == null or _map == null:
		return false
	_command = null
	_summary_label.text = "Generating…"
	_summary_label.remove_theme_color_override("font_color")
	if is_generating():
		_job.progress.cancel()
		_restart = true
	else:
		_start_job(settings)
	_update_buttons()
	return true


## Returns true while a preview is being generated in the background.
func is_generating() -> bool:
	return _thread != null


## Cancels the preview being generated, if any.
func stop_preview() -> void:
	_restart = false
	if is_generating():
		_job.progress.cancel()
		_summary_label.text = "Preview stopped."
	_update_buttons()


## Returns the command Apply would run, or null if the preview is out of date.
func get_command() -> GenerateCommand:
	return _command


## Returns the preview image (null before the first preview).
func get_preview_image() -> Image:
	var texture: Texture2D = _preview_rect.texture
	return texture.get_image() if texture != null else null


## Returns the summary text under the preview.
func get_summary() -> String:
	return _summary_label.text


## Applies the previewed generation: emits [signal apply_requested] and closes. Returns
## false if the preview is out of date.
func apply() -> bool:
	if _command == null:
		return false
	var command: GenerateCommand = _command
	hide()
	apply_requested.emit(command)
	return true


func _add_row(grid: GridContainer, label_text: String, control: Control) -> void:
	var label := Label.new()
	label.text = label_text
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


func _start_job(settings: GenerationSettings) -> void:
	var keep_edits: bool = get_apply_mode() == GenerateCommand.Mode.KEEP_EDITS
	var reusable: GenerationResult = _result if settings.to_dict() == _result_settings else null
	_job = GenerationJob.new(
		_map, settings, get_apply_mode(), _biomes, _terrains, reusable,
		_previous if keep_edits and _has_previous else null,
		keep_edits and not _has_previous and not _map.generation.is_empty())
	_is_job_stale = false
	_thread = Thread.new()
	var error: Error = _thread.start(_job.run)
	if error != OK:
		_thread = null
		_job = null
		_summary_label.text = "Could not start generating: %s" % error_string(error)
		_summary_label.add_theme_color_override("font_color", ERROR_COLOR)
		return
	set_process(true)


func _process(_delta: float) -> void:
	if not is_generating():
		return
	if _thread.is_alive():
		_progress_bar.value = _job.progress.ratio()
		return
	_thread.wait_to_finish()
	_thread = null
	set_process(false)
	var job: GenerationJob = _job
	_job = null
	if not _is_job_stale:
		_keep_results(job)
	if _restart:
		_restart = false
		update_preview()
		return
	if job.command != null and not job.progress.is_cancelled():
		_command = job.command
		_show_preview(job.image)
	_update_buttons()


## Remembers what [param job] generated, for later previews (even if it was then cancelled).
func _keep_results(job: GenerationJob) -> void:
	if job.result != null:
		_result = job.result
		_result_settings = job.settings
	if job.previous != null:
		_previous = job.previous
		_previous_key = _map.generation.duplicate(true)
		_has_previous = true


func _show_preview(image: Image) -> void:
	var map_size: Vector2 = _map.layout.offset_rect_bounds(Rect2i(0, 0, _map.grid.width, _map.grid.height)).size
	var fit: float = minf(PREVIEW_SIZE.x / map_size.x, PREVIEW_SIZE.y / map_size.y)
	image.resize(maxi(roundi(map_size.x * fit), 1), maxi(roundi(map_size.y * fit), 1), Image.INTERPOLATE_NEAREST)
	_preview_rect.texture = ImageTexture.create_from_image(image)
	var land_percent: float = 100.0 * _result.land_count / maxf(_result.cell_count(), 1.0)
	var lines: Array[String] = [
		"Land %d %% · %d %s · %d %s" % [roundi(land_percent),
			_result.river_count, "river" if _result.river_count == 1 else "rivers",
			_result.lake_count, "lake" if _result.lake_count == 1 else "lakes"],
		"%d hexes change" % _command.hex_count(),
	]
	if get_apply_mode() == GenerateCommand.Mode.KEEP_EDITS:
		lines[1] += " · %d manual edits kept" % _command.kept_hexes
	if not _command.skipped_layers.is_empty():
		lines.append("Not changed (locked or missing): %s" % ", ".join(_command.skipped_layers))
	_summary_label.text = "\n".join(lines)
	_summary_label.remove_theme_color_override("font_color")


func _on_settings_changed() -> void:
	_command = null
	_restart = false
	if is_generating():
		_job.progress.cancel()
	var valid: bool = get_settings() != null
	if not valid:
		_summary_label.text = "The seed must be a whole number."
		_summary_label.add_theme_color_override("font_color", ERROR_COLOR)
	elif _map != null:
		_summary_label.text = "Preview out of date." if _preview_rect.texture != null else ""
		_summary_label.remove_theme_color_override("font_color")
		if _map.grid.cell_count() <= AUTO_PREVIEW_MAX_HEXES and is_inside_tree():
			_auto_timer.start()
	_update_buttons()


func _on_mode_changed() -> void:
	if _command != null or _is_working():
		update_preview()  # a finished result is reused: only the command changes
	else:
		_on_settings_changed()


## True while the preview that will be shown is being generated (not just winding down).
func _is_working() -> bool:
	return is_generating() and (_restart or not _job.progress.is_cancelled())


func _update_buttons() -> void:
	get_ok_button().disabled = _command == null
	_preview_button.disabled = _map == null or get_settings() == null
	# Small maps take a moment only: no flickering bar and Stop button.
	var show_progress: bool = _is_working() and _map.grid.cell_count() > AUTO_PREVIEW_MAX_HEXES
	if show_progress and not _progress_bar.visible:
		_progress_bar.value = 0.0
	_progress_bar.visible = show_progress
	_preview_button.text = "Stop" if show_progress else "Preview"


func _on_custom_action(action: StringName) -> void:
	if action != &"preview":
		return
	if _is_working():
		stop_preview()
	else:
		update_preview()


func _on_visibility_changed() -> void:
	if not visible:
		_auto_timer.stop()
		_restart = false
		if is_generating():
			_job.progress.cancel()


func _on_confirmed() -> void:
	apply()


func _exit_tree() -> void:
	# A thread must be joined before it is freed.
	if is_generating():
		_job.progress.cancel()
		_thread.wait_to_finish()
		_thread = null
