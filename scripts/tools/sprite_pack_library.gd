class_name SpritePackLibrary
extends RefCounted
## The sprite packs of an editor session: applies [SpritePack]s to a [TerrainRegistry] (each
## folder at most once per session) and remembers imported packs in an app-wide list file
## (default [constant DEFAULT_LIST_PATH]) so they are loaded again at the next start. No UI.

const DEFAULT_LIST_PATH: String = "user://sprite_packs.json"

## Result of loading several pack folders.
class LoadReport:
	extends RefCounted
	## Folders that don't exist.
	var missing: Array[String] = []
	## Packs that failed (broken manifest etc.): "path: error".
	var failed: Array[String] = []
	## Warnings of the packs that loaded, prefixed with the pack name.
	var warnings: Array[String] = []
	## True if any pack was applied (the palette and map need refreshing).
	var changed: bool = false

	## Returns true if there is anything to tell the user.
	func has_problems() -> bool:
		return not (missing.is_empty() and failed.is_empty() and warnings.is_empty())


## Result of [method import_folder].
class ImportResult:
	extends RefCounted
	var pack: SpritePack
	## Null if the pack failed to load.
	var changes: TerrainRegistry.PackChanges


var _registry: TerrainRegistry
var _list_path: String
## Remembered pack folders (absolute), in import order.
var _remembered: Array[String] = []
## Folders already applied to the registry this session.
var _loaded: Array[String] = []


## Uses [param registry] and the list file at [param list_path]; reads the list (a missing
## or broken file means no remembered packs).
func _init(registry: TerrainRegistry, list_path: String = DEFAULT_LIST_PATH) -> void:
	_registry = registry
	_list_path = list_path
	_remembered = _read_list()


## Returns the remembered pack folders, in import order.
func remembered() -> Array[String]:
	return _remembered.duplicate()


## Returns the pack folders applied this session, in load order.
func loaded() -> Array[String]:
	return _loaded.duplicate()


## Returns true if folder [param path] was applied this session.
func is_loaded(path: String) -> bool:
	return _loaded.has(_normalize(path))


## Loads the remembered packs (call once at startup).
func load_remembered() -> LoadReport:
	return ensure_loaded(_remembered)


## Applies the packs in [param paths] that aren't loaded yet, in order (used when opening
## a map). Missing folders and failed packs are reported, not remembered.
func ensure_loaded(paths: Array[String]) -> LoadReport:
	var report := LoadReport.new()
	for raw: String in paths:
		var path: String = _normalize(raw)
		if _loaded.has(path):
			continue
		if not DirAccess.dir_exists_absolute(path):
			report.missing.append(path)
			continue
		var pack: SpritePack = _apply(path)
		if not pack.ok():
			report.failed.append(pack.error)
			continue
		report.changed = true
		for warning: String in pack.warnings:
			report.warnings.append("%s: %s" % [pack.name, warning])
	return report


## Loads folder [param path] as a pack, applies it and remembers it. Importing a folder
## that is already loaded applies it again, so edited sprites are picked up. Returns the
## pack (check [method SpritePack.ok]); on success [code]changes[/code] holds what it
## changed in the registry.
func import_folder(path: String) -> ImportResult:
	var result := ImportResult.new()
	var normalized: String = _normalize(path)
	result.pack = SpritePack.load_folder(normalized)
	if not result.pack.ok():
		return result
	result.changes = _registry.apply_pack(result.pack)
	if not _loaded.has(normalized):
		_loaded.append(normalized)
	if not _remembered.has(normalized):
		_remembered.append(normalized)
		_write_list()
	return result


## Forgets folder [param path] (it won't load at the next start). Already applied sprites
## stay until the app restarts. Returns false if it wasn't remembered.
func forget(path: String) -> bool:
	var normalized: String = _normalize(path)
	if not _remembered.has(normalized):
		return false
	_remembered.erase(normalized)
	_write_list()
	return true


func _apply(path: String) -> SpritePack:
	var pack: SpritePack = SpritePack.load_folder(path)
	if pack.ok():
		_registry.apply_pack(pack)
		_loaded.append(path)
	return pack


func _normalize(path: String) -> String:
	return path.replace("\\", "/").simplify_path()


func _read_list() -> Array[String]:
	var result: Array[String] = []
	if not FileAccess.file_exists(_list_path):
		return result
	var json := JSON.new()
	var parsed: bool = json.parse(FileAccess.get_file_as_string(_list_path)) == OK
	var data: Variant = json.data if parsed else null
	if not data is Dictionary or not data.get("packs") is Array:
		push_warning("Ignoring unreadable sprite pack list: %s" % _list_path)
		return result
	for entry: Variant in data["packs"]:
		if entry is String and not (entry as String).is_empty() and not result.has(_normalize(entry)):
			result.append(_normalize(entry))
	return result


func _write_list() -> void:
	var file := FileAccess.open(_list_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save the sprite pack list to %s: %s" % [
			_list_path, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify({"packs": _remembered}, "\t"))
	file.close()
