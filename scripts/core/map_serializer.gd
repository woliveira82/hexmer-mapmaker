class_name MapSerializer
## Saves and loads [MapData] as versioned, human-readable JSON (see docs/FILE_FORMAT.md).
## Pure data: no Node or UI dependencies. Loading validates everything and reports the
## first problem as an error instead of crashing or silently dropping data. Unknown terrain
## IDs are kept as-is (the renderer shows a placeholder for them).

## Current file format version. Files with a higher version are refused.
const FORMAT_VERSION: int = 5
## Project file extension (without the dot).
const FILE_EXTENSION: String = "hexmer"
const APP_NAME: String = "Hexmer - Map Maker"

## Largest width or height accepted when loading.
const MAX_DIMENSION: int = 4096
## Largest width × height accepted when loading (guards memory against broken files).
const MAX_CELLS: int = 16_777_216

const ORIENTATION_NAMES: Dictionary[HexLayout.HexOrientation, String] = {
	HexLayout.HexOrientation.POINTY_TOP: "pointy_top",
	HexLayout.HexOrientation.FLAT_TOP: "flat_top",
}
const OFFSET_NAMES: Dictionary[HexCoordinates.OffsetType, String] = {
	HexCoordinates.OffsetType.EVEN_R: "even_r",
	HexCoordinates.OffsetType.EVEN_Q: "even_q",
}


## Outcome of a load: either [member map] is set, or [member error] says why not.
class LoadResult:
	extends RefCounted
	## The loaded map, or null on error.
	var map: MapData
	## Editor preferences saved with the map (camera etc.); empty if none.
	var editor_state: Dictionary = {}
	## Terrain IDs the file uses (its terrain table), e.g. to report ones missing from the library.
	var terrain_ids: Array[String] = []
	## Human-readable reason the load failed; empty on success.
	var error: String = ""

	## Returns true if the map loaded.
	func ok() -> bool:
		return error.is_empty() and map != null


# --- Saving ---------------------------------------------------------------------------------

## Returns [param map] as a JSON-compatible Dictionary. [param editor_state] (camera,
## preferences) is stored alongside it unchanged. Sprite pack paths are written relative to
## folder [param project_dir] when given and possible. The same map always gives the same output.
## On a thread, pass a [method MapData.snapshot] and the [method MapCell.terrain_ids] copied
## on the main thread as [param cell_terrains].
static func to_dict(
		map: MapData, editor_state: Dictionary = {}, project_dir: String = "",
		cell_terrains: Array[StringName] = []) -> Dictionary:
	if cell_terrains.is_empty():
		cell_terrains = MapCell.terrain_ids()
	var terrain_ids: Array[String] = []
	var file_indexes: Dictionary[int, int] = {}  # runtime terrain index -> file index
	var layers: Array[Dictionary] = []
	for layer: MapLayer in map.get_layers():
		var entry: Dictionary = {
			"id": layer.id,
			"name": layer.name,
			"visible": layer.visible,
			"locked": layer.locked,
			"rows": _encode_rows(layer, map.grid, cell_terrains, terrain_ids, file_indexes),
		}
		if layer.annotation_count() > 0:
			entry["annotations"] = _encode_annotations(layer, map.grid)
		layers.append(entry)
	var sources: Array[String] = map.terrain_sources.duplicate()
	var packs: Array[String] = []
	for pack_path: String in map.sprite_packs:
		packs.append(pack_path if project_dir.is_empty() else SpritePack.relative_path(pack_path, project_dir))
	return {
		"format_version": FORMAT_VERSION,
		"app": APP_NAME,
		"map": {
			"width": map.grid.width,
			"height": map.grid.height,
			"orientation": ORIENTATION_NAMES[map.layout.orientation],
			"offset": OFFSET_NAMES[map.grid.offset_type],
			"hex_size": [map.layout.hex_size.x, map.layout.hex_size.y],
			"seed": str(map.map_seed),
		},
		"metadata": map.metadata.duplicate(true),
		"terrain_sources": sources,
		"sprite_packs": packs,
		"terrains": terrain_ids,
		"layers": layers,
		"generation": _whole_numbers_as_ints(map.generation),
		"editor": editor_state.duplicate(true),
	}


## Returns [param map] as JSON text (tab-indented; one line per cell row).
## See [method to_dict] for the parameters.
static func to_json(
		map: MapData, editor_state: Dictionary = {}, project_dir: String = "",
		cell_terrains: Array[StringName] = []) -> String:
	return JSON.stringify(to_dict(map, editor_state, project_dir, cell_terrains), "\t", false)


## Writes [param map] to [param path]. Writes a temporary file first and then replaces the
## target, so a failed save never corrupts an existing file. Returns "" or an error message.
## On a thread, see [method to_dict] for [param cell_terrains]; cancelling [param progress]
## leaves the target as it was (and returns "").
static func save_file(
		path: String, map: MapData, editor_state: Dictionary = {},
		cell_terrains: Array[StringName] = [], progress: JobProgress = null) -> String:
	var text: String = to_json(map, editor_state, path.get_base_dir(), cell_terrains)
	if progress != null and progress.is_cancelled():
		return ""
	var temp_path: String = path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return "Could not write \"%s\": %s" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(text)
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temp_path)
		return "Could not write \"%s\": %s" % [path, error_string(write_error)]
	if progress != null and not progress.finish():
		DirAccess.remove_absolute(temp_path)
		return ""
	var rename_error: Error = DirAccess.rename_absolute(temp_path, path)
	if rename_error != OK:
		DirAccess.remove_absolute(temp_path)
		return "Could not replace \"%s\": %s" % [path, error_string(rename_error)]
	return ""


# --- Loading --------------------------------------------------------------------------------

## Reads a map file from [param path].
static func load_file(path: String) -> LoadResult:
	if not FileAccess.file_exists(path):
		return _failure("File not found: \"%s\"." % path)
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty() and FileAccess.get_open_error() != OK:
		return _failure("Could not read \"%s\": %s" % [path, error_string(FileAccess.get_open_error())])
	return from_json(text, path.get_base_dir())


## Parses JSON [param text] into a map. Relative sprite pack paths are resolved against
## folder [param project_dir].
static func from_json(text: String, project_dir: String = "") -> LoadResult:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _failure("Not a valid map file: JSON error on line %d: %s." % [
			json.get_error_line(), json.get_error_message()])
	return from_dict(json.data, project_dir)


## Builds a map from parsed JSON [param data], validating every field. Relative sprite pack
## paths are resolved against folder [param project_dir].
static func from_dict(data: Variant, project_dir: String = "") -> LoadResult:
	if not data is Dictionary:
		return _failure("Not a Hexmer map file (expected a JSON object).")
	var root: Dictionary = data
	if not root.has("format_version"):
		return _failure("Not a Hexmer map file (no \"format_version\").")
	var version: Variant = _to_int(root["format_version"])
	if version == null or version < 1:
		return _failure("Invalid \"format_version\": %s." % str(root["format_version"]))
	if version > FORMAT_VERSION:
		return _failure("This map was saved by a newer version of %s (format %d; this version reads up to %d)." % [
			APP_NAME, version, FORMAT_VERSION])

	var errors := PackedStringArray()
	var map: MapData = _read_map(root, project_dir, errors)
	if not errors.is_empty():
		return _failure(errors[0])
	var result := LoadResult.new()
	result.map = map
	result.editor_state = root.get("editor", {})
	result.terrain_ids.assign(root["terrains"])
	return result


static func _read_map(root: Dictionary, project_dir: String, errors: PackedStringArray) -> MapData:
	var section: Dictionary = _dict(root, "map", errors, true)
	if not errors.is_empty():
		return null
	var width: int = _int_field(section, "width", 1, MAX_DIMENSION, "map", errors)
	var height: int = _int_field(section, "height", 1, MAX_DIMENSION, "map", errors)
	if errors.is_empty() and width * height > MAX_CELLS:
		errors.append("Map is too large: %d × %d hexes (at most %d)." % [width, height, MAX_CELLS])
	var orientation: HexLayout.HexOrientation = _read_orientation(section, errors)
	var offset_type: HexCoordinates.OffsetType = _read_offset_type(section, orientation, errors)
	var hex_size: Vector2 = _read_hex_size(section, errors)
	var map_seed: int = _read_seed(section, errors)
	var metadata: Dictionary = _dict(root, "metadata", errors, false)
	var generation: Dictionary = _dict(root, "generation", errors, false)
	var sources: Array[String] = _string_array(root, "terrain_sources", errors, false)
	var packs: Array[String] = _string_array(root, "sprite_packs", errors, false)
	var terrains: Array[String] = _string_array(root, "terrains", errors, true)
	if root.has("editor") and not root["editor"] is Dictionary:
		errors.append("\"editor\" must be an object.")
	if not errors.is_empty():
		return null
	if packs.has(""):
		errors.append("\"sprite_packs\" has an empty path.")
		return null
	for i: int in terrains.size():
		if terrains[i].is_empty() or terrains.find(terrains[i]) != i:
			errors.append("\"terrains\" has an empty or duplicate ID at position %d." % i)
			return null

	var grid := HexGrid.new(width, height, offset_type)
	var map := MapData.new(grid, HexLayout.new(orientation, hex_size))
	map.map_seed = map_seed
	map.metadata = metadata
	map.generation = _whole_numbers_as_ints(generation)
	map.terrain_sources = sources
	for pack_path: String in packs:
		map.sprite_packs.append(SpritePack.resolve_path(pack_path, project_dir))
	_read_layers(root, map, terrains, errors)
	return map if errors.is_empty() else null


static func _read_orientation(section: Dictionary, errors: PackedStringArray) -> HexLayout.HexOrientation:
	var value: Variant = section.get("orientation")
	for orientation: HexLayout.HexOrientation in ORIENTATION_NAMES:
		if value is String and value == ORIENTATION_NAMES[orientation]:
			return orientation
	errors.append("\"map.orientation\" must be one of %s." % ", ".join(PackedStringArray(ORIENTATION_NAMES.values())))
	return HexLayout.HexOrientation.POINTY_TOP


## Files from before format 5 don't say: all their maps are even-r, flat-top ones included.
static func _read_offset_type(
		section: Dictionary, orientation: HexLayout.HexOrientation,
		errors: PackedStringArray) -> HexCoordinates.OffsetType:
	var value: Variant = section.get("offset", OFFSET_NAMES[HexCoordinates.OffsetType.EVEN_R])
	for type: HexCoordinates.OffsetType in OFFSET_NAMES:
		if value is String and value == OFFSET_NAMES[type]:
			if type != HexCoordinates.OffsetType.EVEN_R and type != HexLayout.offset_type_for(orientation):
				errors.append("\"map.offset\" %s doesn't fit \"map.orientation\" %s." % [value, ORIENTATION_NAMES[orientation]])
			return type
	errors.append("\"map.offset\" must be one of %s." % ", ".join(PackedStringArray(OFFSET_NAMES.values())))
	return HexCoordinates.OffsetType.EVEN_R


static func _read_hex_size(section: Dictionary, errors: PackedStringArray) -> Vector2:
	var value: Variant = section.get("hex_size")
	if value is Array and value.size() == 2:
		var x: Variant = value[0]
		var y: Variant = value[1]
		if (x is float or x is int) and (y is float or y is int) \
				and is_finite(x) and is_finite(y) and x > 0.0 and y > 0.0:
			return Vector2(x, y)
	errors.append("\"map.hex_size\" must be two positive numbers, e.g. [32, 32].")
	return Vector2.ONE


## Seeds are saved as strings because JSON numbers lose precision above 2^53.
static func _read_seed(section: Dictionary, errors: PackedStringArray) -> int:
	var value: Variant = section.get("seed", "0")
	if value is String and value.is_valid_int():
		return value.to_int()
	var number: Variant = _to_int(value)
	if number != null:
		return number
	errors.append("\"map.seed\" must be an integer.")
	return 0


static func _read_layers(
		root: Dictionary, map: MapData, terrains: Array[String], errors: PackedStringArray) -> void:
	var value: Variant = root.get("layers")
	if not value is Array or value.is_empty():
		errors.append("\"layers\" must be a non-empty list.")
		return
	# File terrain index -> runtime code base (index 0 = empty).
	var code_bases := PackedInt32Array([MapCell.EMPTY])
	for id: String in terrains:
		code_bases.append(MapCell.terrain_index(StringName(id)) << MapCell.VARIANT_BITS)
	var layers: Array = value
	for i: int in layers.size():
		var context: String = "Layer %d" % (i + 1)
		if not layers[i] is Dictionary:
			errors.append("%s must be an object." % context)
			return
		var entry: Dictionary = layers[i]
		var id: int = _int_field(entry, "id", 1, 0x7FFFFFFF, context, errors)
		var layer_name: Variant = entry.get("name")
		if not layer_name is String:
			errors.append("%s: \"name\" must be a string." % context)
		var is_visible: bool = _bool_field(entry, "visible", true, context, errors)
		var is_locked: bool = _bool_field(entry, "locked", false, context, errors)
		if not errors.is_empty():
			return
		context = "Layer %d (\"%s\")" % [i + 1, layer_name]
		if map.get_layer(id) != null:
			errors.append("%s: duplicate layer id %d." % [context, id])
			return
		var codes: PackedInt32Array = _decode_rows(entry.get("rows"), map.grid, code_bases, context, errors)
		if not errors.is_empty():
			return
		var layer := MapLayer.new(id, layer_name, map.grid)
		layer.visible = is_visible
		layer.locked = is_locked
		layer.set_all_codes(codes)
		_read_annotations(entry, layer, map.grid, context, errors)
		if not errors.is_empty():
			return
		map.insert_layer(layer)


# --- Cell rows ------------------------------------------------------------------------------

## Encodes a layer as one string per row of run-length tokens "count:terrain:variant"
## (terrain 0 = empty; others index [param terrain_ids] from 1), registering new terrains.
static func _encode_rows(
		layer: MapLayer, grid: HexGrid, cell_terrains: Array[StringName], terrain_ids: Array[String],
		file_indexes: Dictionary[int, int]) -> Array[String]:
	var rows: Array[String] = []
	var width: int = grid.width
	if layer.cell_count() == 0:
		var empty_row: String = "%d:0:0" % width
		for row: int in grid.height:
			rows.append(empty_row)
		return rows
	var codes: PackedInt32Array = layer.get_codes()
	for row: int in grid.height:
		var base: int = row * width
		var tokens := PackedStringArray()
		var run_code: int = codes[base]
		var run: int = 1
		for col: int in range(1, width):
			var code: int = codes[base + col]
			if code == run_code:
				run += 1
			else:
				tokens.append(_token(run, run_code, cell_terrains, terrain_ids, file_indexes))
				run_code = code
				run = 1
		tokens.append(_token(run, run_code, cell_terrains, terrain_ids, file_indexes))
		rows.append(" ".join(tokens))
	return rows


static func _token(
		run: int, code: int, cell_terrains: Array[StringName], terrain_ids: Array[String],
		file_indexes: Dictionary[int, int]) -> String:
	if code == MapCell.EMPTY:
		return "%d:0:0" % run
	var runtime_index: int = code >> MapCell.VARIANT_BITS
	var file_index: int = file_indexes.get(runtime_index, 0)
	if file_index == 0:
		terrain_ids.append(String(cell_terrains[runtime_index]))
		file_index = terrain_ids.size()
		file_indexes[runtime_index] = file_index
	return "%d:%d:%d" % [run, file_index, code & MapCell.VARIANT_MASK]


static func _decode_rows(
		value: Variant, grid: HexGrid, code_bases: PackedInt32Array, context: String,
		errors: PackedStringArray) -> PackedInt32Array:
	var codes := PackedInt32Array()
	if not value is Array or value.size() != grid.height:
		errors.append("%s: \"rows\" must be a list of %d strings." % [context, grid.height])
		return codes
	codes.resize(grid.width * grid.height)
	var rows: Array = value
	var terrain_count: int = code_bases.size() - 1
	for row: int in grid.height:
		if not rows[row] is String:
			errors.append("%s, row %d: expected a string." % [context, row])
			return codes
		var index: int = row * grid.width
		var row_end: int = index + grid.width
		for token: String in (rows[row] as String).split(" ", false):
			var parts: PackedStringArray = token.split(":")
			if parts.size() != 3 or not parts[0].is_valid_int() or not parts[1].is_valid_int() \
					or not parts[2].is_valid_int():
				errors.append("%s, row %d: bad cell run \"%s\" (expected count:terrain:variant)." % [
					context, row, token])
				return codes
			var run: int = parts[0].to_int()
			var terrain: int = parts[1].to_int()
			var variant: int = parts[2].to_int()
			if run < 1 or index + run > row_end:
				errors.append("%s, row %d: cell runs don't add up to the map width %d." % [
					context, row, grid.width])
				return codes
			if terrain < 0 or terrain > terrain_count:
				errors.append("%s, row %d: terrain %d is not in \"terrains\" (1–%d)." % [
					context, row, terrain, terrain_count])
				return codes
			if variant < 0 or variant > MapCell.VARIANT_MASK:
				errors.append("%s, row %d: variant %d is out of range." % [context, row, variant])
				return codes
			var code: int = MapCell.EMPTY if terrain == 0 else (code_bases[terrain] | variant)
			if code != MapCell.EMPTY:
				for i: int in range(index, index + run):
					codes[i] = code
			index += run
		if index != row_end:
			errors.append("%s, row %d: cell runs don't add up to the map width %d." % [
				context, row, grid.width])
			return codes
	return codes


# --- Annotations ----------------------------------------------------------------------------

## Returns the layer's annotations as JSON objects, sorted by row and column so the same map
## always gives the same output.
static func _encode_annotations(layer: MapLayer, grid: HexGrid) -> Array[Dictionary]:
	var annotations: Dictionary[Vector2i, MapAnnotation] = layer.get_annotations()
	var hexes: Array[Vector2i] = annotations.keys()
	hexes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var oa: Vector2i = grid.to_offset(a)
		var ob: Vector2i = grid.to_offset(b)
		return oa.y < ob.y or (oa.y == ob.y and oa.x < ob.x))
	var result: Array[Dictionary] = []
	for hex: Vector2i in hexes:
		var annotation: MapAnnotation = annotations[hex]
		result.append({
			"q": hex.x,
			"r": hex.y,
			"text": annotation.text,
			"marker": MapAnnotation.MARKER_NAMES[annotation.marker],
			"color": "#" + annotation.color.to_html(true),
			"size": annotation.size,
		})
	return result


static func _read_annotations(
		entry: Dictionary, layer: MapLayer, grid: HexGrid, context: String,
		errors: PackedStringArray) -> void:
	if not entry.has("annotations"):
		return
	var value: Variant = entry["annotations"]
	if not value is Array:
		errors.append("%s: \"annotations\" must be a list." % context)
		return
	var items: Array = value
	for i: int in items.size():
		var where: String = "%s, annotation %d" % [context, i + 1]
		if not items[i] is Dictionary:
			errors.append("%s must be an object." % where)
			return
		var item: Dictionary = items[i]
		var q: Variant = _to_int(item.get("q"))
		var r: Variant = _to_int(item.get("r"))
		if q == null or r == null or not grid.contains(Vector2i(q, r)):
			errors.append("%s: \"q\" and \"r\" must be the axial coordinates of a hex in the map." % where)
			return
		var hex := Vector2i(q, r)
		var text: Variant = item.get("text", "")
		if not text is String or (text as String).length() > MapAnnotation.MAX_TEXT_LENGTH:
			errors.append("%s: \"text\" must be a string of at most %d characters." % [
				where, MapAnnotation.MAX_TEXT_LENGTH])
			return
		var marker_name: Variant = item.get("marker", "none")
		var marker: int = MapAnnotation.marker_from_name(marker_name) if marker_name is String else -1
		if marker < 0:
			errors.append("%s: \"marker\" must be one of %s." % [
				where, ", ".join(PackedStringArray(MapAnnotation.MARKER_NAMES.values()))])
			return
		var color_text: Variant = item.get("color", "#" + MapAnnotation.DEFAULT_COLOR.to_html(true))
		if not color_text is String or not Color.html_is_valid(color_text):
			errors.append("%s: \"color\" must be an HTML colour such as \"#ffcc00\"." % where)
			return
		var size: Variant = item.get("size", MapAnnotation.DEFAULT_SIZE)
		if not (size is float or size is int) or not is_finite(size) \
				or size < MapAnnotation.MIN_SIZE or size > MapAnnotation.MAX_SIZE:
			errors.append("%s: \"size\" must be a number from %s to %s." % [
				where, MapAnnotation.MIN_SIZE, MapAnnotation.MAX_SIZE])
			return
		var annotation := MapAnnotation.new(text, marker as MapAnnotation.Marker, Color.html(color_text), size)
		if annotation.is_empty():
			errors.append("%s has no text and no marker." % where)
			return
		if layer.get_annotation(hex) != null:
			errors.append("%s: hex (%d, %d) already has an annotation on this layer." % [where, q, r])
			return
		layer.set_annotation(hex, annotation)


# --- Field helpers --------------------------------------------------------------------------

static func _failure(message: String) -> LoadResult:
	var result := LoadResult.new()
	result.error = message
	return result


## Returns [param value] as an int if it is an integral number, else null.
static func _to_int(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 9.0e15:
		return int(value)
	return null


static func _int_field(
		dict: Dictionary, key: String, min_value: int, max_value: int, context: String,
		errors: PackedStringArray) -> int:
	var number: Variant = _to_int(dict.get(key))
	if number == null or number < min_value or number > max_value:
		errors.append("%s: \"%s\" must be an integer from %d to %d." % [
			context, key, min_value, max_value])
		return min_value
	return number


static func _bool_field(
		dict: Dictionary, key: String, default: bool, context: String,
		errors: PackedStringArray) -> bool:
	var value: Variant = dict.get(key, default)
	if not value is bool:
		errors.append("%s: \"%s\" must be true or false." % [context, key])
		return default
	return value


static func _dict(
		dict: Dictionary, key: String, errors: PackedStringArray, required: bool) -> Dictionary:
	if not dict.has(key):
		if required:
			errors.append("Missing \"%s\" section." % key)
		return {}
	if not dict[key] is Dictionary:
		errors.append("\"%s\" must be an object." % key)
		return {}
	return dict[key]


## Returns a copy of [param dict] whose whole-number floats are ints. JSON reads every number
## as a float; this keeps integer settings integers, so save → load → save gives the same text.
static func _whole_numbers_as_ints(dict: Dictionary) -> Dictionary:
	var result: Dictionary = dict.duplicate(true)
	for key: Variant in result:
		var value: Variant = result[key]
		if value is float and is_finite(value) and value == floorf(value) and absf(value) < 9.0e15:
			result[key] = int(value)
	return result


static func _string_array(
		dict: Dictionary, key: String, errors: PackedStringArray, required: bool) -> Array[String]:
	var result: Array[String] = []
	if not dict.has(key):
		if required:
			errors.append("Missing \"%s\" list." % key)
		return result
	var value: Variant = dict[key]
	if not value is Array:
		errors.append("\"%s\" must be a list of strings." % key)
		return result
	for item: Variant in value:
		if not item is String:
			errors.append("\"%s\" must be a list of strings." % key)
			return result
		result.append(item)
	return result
