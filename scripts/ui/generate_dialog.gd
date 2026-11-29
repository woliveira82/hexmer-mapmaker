class_name GenerateDialog
extends ConfirmationDialog
## "Generate map": seed, generator settings, Keep manual edits / Replace everything, and a
## preview of exactly what Apply will write (one pixel per hex, terrain colours). Apply is
## enabled once the preview matches the settings; it emits [signal apply_requested] with a
## [GenerateCommand] for the caller to run as one undo step. Small maps preview
## automatically as settings change; large ones use the Preview button. Generation runs on
## the main thread.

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
var _auto_timer: Timer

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

	_preview_button = add_button("Preview", false, "preview")
	_preview_button.tooltip_text = "Generate the map with these settings and show it here."
	custom_action.connect(_on_custom_action)
	_auto_timer = Timer.new()
	_auto_timer.one_shot = true
	_auto_timer.wait_time = AUTO_PREVIEW_DELAY
	_auto_timer.timeout.connect(update_preview)
	add_child(_auto_timer)
	confirmed.connect(_on_confirmed)
	set_settings(GenerationSettings.new())
	randomize_seed()


## Shows the dialog for [param map]. Starts from the map's last generation settings if it
## has any (otherwise keeps the dialog's current values).
func open_for(map: MapData, terrains: TerrainRegistry, biomes: BiomeRegistry) -> void:
	if map != _map or map.generation != _previous_key:
		_has_previous = false
		_previous = null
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


## Generates (if the settings changed since the last preview) and shows the preview.
## Returns false if the settings are invalid or there is no map.
func update_preview() -> bool:
	_auto_timer.stop()
	var settings: GenerationSettings = get_settings()
	if settings == null or _map == null:
		return false
	if _result == null or settings.to_dict() != _result_settings:
		_result = MapGenerator.generate(_map.grid, settings, _biomes, _terrains)
		_result_settings = settings.to_dict()
	var previous: GenerationResult = null
	if get_apply_mode() == GenerateCommand.Mode.KEEP_EDITS:
		previous = _previous_result()
	_command = GenerateCommand.create(_map, _result, settings, get_apply_mode(), previous)
	_show_preview()
	_update_buttons()
	return true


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


func _previous_result() -> GenerationResult:
	if not _has_previous:
		_previous = GenerateCommand.previous_result(_map, _biomes, _terrains)
		_previous_key = _map.generation.duplicate(true)
		_has_previous = true
	return _previous


func _show_preview() -> void:
	var layers: Array[PackedInt32Array] = []
	for layer: MapLayer in _map.get_layers():
		if layer.visible:
			layers.append(_command.codes_after(layer.id))
	var image: Image = GenerationPreview.render(_map.grid.width, _map.grid.height, layers, _terrains)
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
	if _result != null and _command != null:
		update_preview()  # same result, only the command changes
	else:
		_on_settings_changed()


func _update_buttons() -> void:
	get_ok_button().disabled = _command == null
	_preview_button.disabled = _map == null or get_settings() == null


func _on_custom_action(action: StringName) -> void:
	if action != &"preview":
		return
	# Let "Generating…" draw before the (blocking) generation starts.
	_summary_label.text = "Generating…"
	_summary_label.remove_theme_color_override("font_color")
	await get_tree().process_frame
	await get_tree().process_frame
	update_preview()


func _on_confirmed() -> void:
	apply()
