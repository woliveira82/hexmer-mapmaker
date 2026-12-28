class_name SpritePack
extends RefCounted
## A folder of terrain sprites on disk, loaded at runtime (see docs/FILE_FORMAT.md,
## "Sprite packs"). Pure data: no Node or UI dependencies.
##
## Files named [code]<terrain_id>_<n>.png[/code] (or [code].webp[/code]) become variant n of
## that terrain; [code]<terrain_id>.png[/code] is a single variant. An optional
## [code]pack.json[/code] adds a pack name and, per terrain, a display name, category,
## placeholder colour and an explicit variant file list. Problems with single files or
## entries are collected in [member warnings] and skipped; only an unreadable folder or a
## broken manifest fails the whole pack ([member error]).

const MANIFEST_FILE: String = "pack.json"
const IMAGE_EXTENSIONS: Array[String] = ["png", "webp"]
## Sprites larger than this on either side are skipped (guards memory).
const MAX_SPRITE_SIZE: int = 2048
## Category for new terrains that the manifest doesn't place in one.
const DEFAULT_CATEGORY: String = "Imported"


## One terrain the pack defines or re-skins. Empty strings / [member has_color] false mean
## "not set": re-skinning keeps the existing terrain's value.
class Entry:
	extends RefCounted
	var id: StringName
	var display_name: String = ""
	var category: String = ""
	var color: Color = Color.MAGENTA
	var has_color: bool = false
	## Loaded sprite variants, in variant order. May be empty (manifest-only entry).
	var variants: Array[Texture2D] = []
	## Source file of each variant, relative to the pack folder.
	var files: Array[String] = []
	## Placement properties the manifest sets, by [TerrainDefinition] property name
	## ("kind", "sprite_scale", "sprite_offset", "random_flip", "random_rotation").
	var placement: Dictionary[String, Variant] = {}


## Absolute folder path the pack was loaded from.
var path: String = ""
## Pack name (manifest "name", else the folder name).
var name: String = ""
## Terrains in the pack, in manifest order, then by ID for convention-only terrains.
var entries: Array[Entry] = []
## Non-fatal problems (skipped files and entries), human-readable.
var warnings: Array[String] = []
## Why the pack could not be loaded; empty on success.
var error: String = ""


## Returns true if the pack loaded (it may still have [member warnings]).
func ok() -> bool:
	return error.is_empty()


## Returns the entry for [param id], or null.
func get_entry(id: StringName) -> Entry:
	for entry: Entry in entries:
		if entry.id == id:
			return entry
	return null


## Loads the pack in folder [param folder]. Always returns a pack; check [method ok].
static func load_folder(folder: String) -> SpritePack:
	var pack := SpritePack.new()
	pack.path = folder.simplify_path()
	pack.name = pack.path.get_file()
	if not DirAccess.dir_exists_absolute(pack.path):
		pack.error = "Sprite pack folder not found: \"%s\"." % pack.path
		return pack
	var files: PackedStringArray = DirAccess.get_files_at(pack.path)
	files.sort()
	var manifest_entries: Array = []
	if files.has(MANIFEST_FILE):
		manifest_entries = pack._read_manifest()
		if not pack.ok():
			return pack
	var claimed: Dictionary[String, bool] = {}
	for raw: Variant in manifest_entries:
		pack._add_manifest_entry(raw, files, claimed)
	pack._add_convention_files(files, claimed)
	if pack.entries.is_empty():
		pack.warnings.append("No sprites or terrains found in \"%s\"." % pack.path)
	return pack


## Returns true if [param id] is a usable terrain ID: lowercase letters, digits and
## underscores, starting with a letter.
static func is_valid_id(id: String) -> bool:
	var regex := RegEx.create_from_string("^[a-z][a-z0-9_]*$")
	return regex.search(id) != null


## Splits an image file name into [terrain_id, variant] following the naming convention,
## or returns [] if the name doesn't match. "pine_forest_2.png" → ["pine_forest", 2],
## "volcano.webp" → ["volcano", 0].
static func parse_file_name(file_name: String) -> Array:
	if not IMAGE_EXTENSIONS.has(file_name.get_extension().to_lower()):
		return []
	var base: String = file_name.get_basename()
	var cut: int = base.rfind("_")
	if cut > 0 and base.substr(cut + 1).is_valid_int() and base.substr(cut + 1).to_int() >= 0:
		var stem: String = base.substr(0, cut)
		return [stem, base.substr(cut + 1).to_int()] if is_valid_id(stem) else []
	return [base, 0] if is_valid_id(base) else []


## Returns a display name for an ID without one: "pine_forest" → "Pine Forest".
static func humanize(id: String) -> String:
	return id.replace("_", " ").capitalize()


## Returns the average colour of [param image]'s opaque-ish pixels (alpha-weighted), used
## as the placeholder colour of new terrains without one. Opaque grey if fully transparent.
static func average_color(image: Image) -> Color:
	var sample: Image = image.duplicate()
	if sample.is_compressed():
		sample.decompress()
	sample.convert(Image.FORMAT_RGBA8)
	sample.resize(mini(16, sample.get_width()), mini(16, sample.get_height()), Image.INTERPOLATE_BILINEAR)
	var total := Vector3.ZERO
	var weight: float = 0.0
	for y: int in sample.get_height():
		for x: int in sample.get_width():
			var pixel: Color = sample.get_pixel(x, y)
			total += Vector3(pixel.r, pixel.g, pixel.b) * pixel.a
			weight += pixel.a
	if weight <= 0.0:
		return Color(0.5, 0.5, 0.5)
	total /= weight
	return Color(total.x, total.y, total.z)


# --- Loading helpers ------------------------------------------------------------------------

## Parses pack.json; sets [member error] on a broken manifest. Returns its "terrains" list.
func _read_manifest() -> Array:
	var manifest_path: String = path.path_join(MANIFEST_FILE)
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(manifest_path)) != OK:
		error = "%s: JSON error on line %d: %s." % [manifest_path, json.get_error_line(), json.get_error_message()]
		return []
	if not json.data is Dictionary:
		error = "%s: expected a JSON object." % manifest_path
		return []
	var root: Dictionary = json.data
	if root.has("name"):
		if root["name"] is String and not (root["name"] as String).strip_edges().is_empty():
			name = (root["name"] as String).strip_edges()
		else:
			warnings.append("%s: \"name\" must be a non-empty string; using the folder name." % MANIFEST_FILE)
	var terrains: Variant = root.get("terrains", [])
	if not terrains is Array:
		error = "%s: \"terrains\" must be a list." % manifest_path
		return []
	return terrains


func _add_manifest_entry(raw: Variant, files: PackedStringArray, claimed: Dictionary[String, bool]) -> void:
	if not raw is Dictionary or not raw.get("id") is String or not is_valid_id(raw["id"]):
		warnings.append("%s: skipped a terrain without a valid \"id\" (lowercase letters, digits, _)." % MANIFEST_FILE)
		return
	var data: Dictionary = raw
	var id := StringName(data["id"])
	if get_entry(id) != null:
		warnings.append("%s: duplicate terrain \"%s\" skipped." % [MANIFEST_FILE, id])
		return
	var entry := Entry.new()
	entry.id = id
	entry.display_name = _optional_string(data, "name", id)
	entry.category = _optional_string(data, "category", id)
	if data.has("color"):
		if data["color"] is String and Color.html_is_valid(data["color"]):
			entry.color = Color.html(data["color"])
			entry.has_color = true
		else:
			warnings.append("%s: terrain \"%s\" has an invalid \"color\" (use \"#rrggbb\")." % [MANIFEST_FILE, id])
	_read_placement(entry, data)
	var variant_files: Array[String] = []
	if data.has("variants"):
		if data["variants"] is Array:
			for file: Variant in data["variants"]:
				if file is String and files.has(file):
					variant_files.append(file)
				else:
					warnings.append("%s: terrain \"%s\": sprite \"%s\" not found." % [MANIFEST_FILE, id, str(file)])
		else:
			warnings.append("%s: terrain \"%s\": \"variants\" must be a list of file names." % [MANIFEST_FILE, id])
	else:
		variant_files = _convention_files_for(id, files)
	for file: String in variant_files:
		claimed[file] = true
		_load_variant(entry, file)
	entries.append(entry)


## Adds terrains for image files the manifest didn't claim, grouped by ID.
func _add_convention_files(files: PackedStringArray, claimed: Dictionary[String, bool]) -> void:
	var by_id: Dictionary[String, Array] = {}
	var ids: Array[String] = []
	for file: String in files:
		if claimed.has(file) or not IMAGE_EXTENSIONS.has(file.get_extension().to_lower()):
			continue
		var parsed: Array = parse_file_name(file)
		if parsed.is_empty():
			warnings.append("Skipped \"%s\": name it <terrain_id>_<n>.png (lowercase letters, digits, _)." % file)
			continue
		if get_entry(StringName(parsed[0])) != null:
			continue  # Manifest entry with an explicit variant list; extra files ignored.
		if not by_id.has(parsed[0]):
			by_id[parsed[0]] = []
			ids.append(parsed[0])
		by_id[parsed[0]].append(file)
	ids.sort()
	for id: String in ids:
		var entry := Entry.new()
		entry.id = StringName(id)
		for file: String in _sorted_by_variant(by_id[id]):
			_load_variant(entry, file)
		if not entry.variants.is_empty():
			entries.append(entry)


func _convention_files_for(id: StringName, files: PackedStringArray) -> Array[String]:
	var matching: Array = []
	for file: String in files:
		var parsed: Array = parse_file_name(file)
		if not parsed.is_empty() and parsed[0] == String(id):
			matching.append(file)
	return _sorted_by_variant(matching)


## Orders convention file names by their variant number (then by name for ties).
func _sorted_by_variant(file_names: Array) -> Array[String]:
	var sorted: Array = file_names.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool:
		var va: int = parse_file_name(a)[1]
		var vb: int = parse_file_name(b)[1]
		return va < vb if va != vb else a < b)
	var result: Array[String] = []
	result.assign(sorted)
	return result


func _load_variant(entry: Entry, file: String) -> void:
	var image := Image.load_from_file(path.path_join(file))
	if image == null or image.is_empty():
		warnings.append("Could not read sprite \"%s\"." % file)
		return
	if image.get_width() > MAX_SPRITE_SIZE or image.get_height() > MAX_SPRITE_SIZE:
		warnings.append("Skipped \"%s\": %d × %d px is larger than %d px." % [
			file, image.get_width(), image.get_height(), MAX_SPRITE_SIZE])
		return
	if entry.variants.is_empty() and not entry.has_color:
		entry.color = average_color(image)
	entry.variants.append(ImageTexture.create_from_image(image))
	entry.files.append(file)


## Reads the optional placement fields of a manifest terrain into [code]entry.placement[/code].
func _read_placement(entry: Entry, data: Dictionary) -> void:
	var id: StringName = entry.id
	if data.has("kind"):
		match data["kind"]:
			"terrain":
				entry.placement["kind"] = TerrainDefinition.Kind.TERRAIN
			"object":
				entry.placement["kind"] = TerrainDefinition.Kind.OBJECT
			_:
				warnings.append("%s: terrain \"%s\": \"kind\" must be \"terrain\" or \"object\"." % [MANIFEST_FILE, id])
	if data.has("scale"):
		var value: Variant = data["scale"]
		if (value is float or value is int) and value >= TerrainDefinition.MIN_SPRITE_SCALE \
				and value <= TerrainDefinition.MAX_SPRITE_SCALE:
			entry.placement["sprite_scale"] = float(value)
		else:
			warnings.append("%s: terrain \"%s\": \"scale\" must be a number from %s to %s." % [
				MANIFEST_FILE, id, TerrainDefinition.MIN_SPRITE_SCALE, TerrainDefinition.MAX_SPRITE_SCALE])
	if data.has("offset"):
		var value: Variant = data["offset"]
		if value is Array and value.size() == 2 and (value[0] is float or value[0] is int) \
				and (value[1] is float or value[1] is int) and absf(value[0]) <= 1.0 and absf(value[1]) <= 1.0:
			entry.placement["sprite_offset"] = Vector2(value[0], value[1])
		else:
			warnings.append("%s: terrain \"%s\": \"offset\" must be [x, y] in hex sizes, each from -1 to 1." % [
				MANIFEST_FILE, id])
	for key: String in ["random_flip", "random_rotation"]:
		if data.has(key):
			if data[key] is bool:
				entry.placement[key] = data[key]
			else:
				warnings.append("%s: terrain \"%s\": \"%s\" must be true or false." % [MANIFEST_FILE, id, key])


func _optional_string(data: Dictionary, key: String, id: StringName) -> String:
	if not data.has(key):
		return ""
	if data[key] is String:
		return (data[key] as String).strip_edges()
	warnings.append("%s: terrain \"%s\": \"%s\" must be a string." % [MANIFEST_FILE, id, key])
	return ""


# --- Paths ----------------------------------------------------------------------------------

## Returns [param target] relative to folder [param base] ("../packs/forest"), or
## [param target] unchanged if they don't share a root (e.g. another drive).
static func relative_path(target: String, base: String) -> String:
	var t: PackedStringArray = _path_parts(target)
	var b: PackedStringArray = _path_parts(base)
	if t.is_empty() or b.is_empty() or t[0].to_lower() != b[0].to_lower():
		return target
	var common: int = 0
	while common < t.size() and common < b.size() and t[common] == b[common]:
		common += 1
	var parts := PackedStringArray()
	for i: int in b.size() - common:
		parts.append("..")
	parts.append_array(t.slice(common))
	return "." if parts.is_empty() else "/".join(parts)


## Returns [param stored] as an absolute path: relative paths are taken from folder [param base].
static func resolve_path(stored: String, base: String) -> String:
	var normalized: String = stored.replace("\\", "/")
	if normalized.is_absolute_path() or base.is_empty():
		return normalized.simplify_path()
	return base.replace("\\", "/").path_join(normalized).simplify_path()


## Splits an absolute path into [root, part, ...]; root is e.g. "C:", "/", "user:". Empty
## for relative paths.
static func _path_parts(p: String) -> PackedStringArray:
	var normalized: String = p.replace("\\", "/").simplify_path()
	if not normalized.is_absolute_path():
		return PackedStringArray()
	var root: String
	var rest: String
	if normalized.begins_with("/"):
		root = "/"
		rest = normalized.substr(1)
	else:
		var scheme: int = normalized.find("/")
		root = normalized.substr(0, scheme).trim_suffix("/")
		rest = normalized.substr(scheme + 1).lstrip("/")
	var parts := PackedStringArray([root])
	for part: String in rest.split("/", false):
		parts.append(part)
	return parts
