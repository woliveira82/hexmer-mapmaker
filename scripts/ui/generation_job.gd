class_name GenerationJob
extends RefCounted
## One preview of the Generate map dialog: generates the terrain, works out the
## [GenerateCommand] and renders the preview image. Create it on the main thread, where it
## copies what it needs; [method run] uses only those copies and may run on a [Thread]. Read
## the results once the thread has finished.

## Progress after generating; the rest is the command and the preview image.
const GENERATED_RATIO: float = 0.8

var progress := JobProgress.new()
var map: MapData
## [method GenerationSettings.to_dict] of the settings used.
var settings: Dictionary
## Generated terrain; null until generated.
var result: GenerationResult
## The map's previous generation, if it had to be regenerated; null until then.
var previous: GenerationResult
## Outcome, null if cancelled.
var command: GenerateCommand
var image: Image

var _generator: MapGenerator.Job
var _previous_generator: MapGenerator.Job
var _command: GenerateCommand
var _layer_ids: Array[int] = []
var _layer_codes: Array[PackedInt32Array] = []
var _colors: PackedColorArray


## Prepares generating [param p_map] with [param p_settings]. [param p_result] and
## [param p_previous] are results from earlier jobs to reuse, or null. With
## [param needs_previous], the map's last generation is regenerated from its saved settings.
func _init(
		p_map: MapData, p_settings: GenerationSettings, mode: GenerateCommand.Mode,
		biomes: BiomeRegistry, terrains: TerrainRegistry, p_result: GenerationResult,
		p_previous: GenerationResult, needs_previous: bool) -> void:
	map = p_map
	settings = p_settings.to_dict()
	result = p_result
	previous = p_previous
	if result == null:
		_generator = MapGenerator.Job.new(map.grid, p_settings, biomes, terrains)
	if needs_previous:
		var previous_settings := GenerationSettings.new()
		previous_settings.apply_dict(map.generation)
		_previous_generator = MapGenerator.Job.new(map.grid, previous_settings, biomes, terrains)
	_command = GenerateCommand.plan(map, p_settings, mode)
	for layer: MapLayer in map.get_layers():
		if layer.visible:
			_layer_ids.append(layer.id)
			_layer_codes.append(layer.get_codes())
	# After the generators: they may add terrain indexes.
	_colors = GenerationPreview.terrain_colors(terrains)


## Does the work. Stops early if [member progress] is cancelled; [member result] and
## [member previous] are still valid if they were finished by then.
func run() -> void:
	var share: float = GENERATED_RATIO
	if _previous_generator != null:
		share = GENERATED_RATIO / 2.0 if _generator != null else GENERATED_RATIO
		previous = _previous_generator.run(progress, 0.0, share)
		if previous == null:
			return
	if _generator != null:
		result = _generator.run(progress, GENERATED_RATIO - share, GENERATED_RATIO)
		if result == null:
			return
	_command.build(result, previous)
	if not progress.report(0.9):
		return
	for i: int in _layer_ids.size():
		if _command.writes_layer(_layer_ids[i]):
			_layer_codes[i] = _command.codes_after(_layer_ids[i])
	image = GenerationPreview.render_with_colors(map.grid.width, map.grid.height, _layer_codes, _colors)
	command = _command
