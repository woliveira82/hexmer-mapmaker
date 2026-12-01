class_name SpritePackLibrary
extends RefCounted
## The sprite packs of an editor session: applies [SpritePack]s to a [TerrainRegistry] (each
## folder at most once per session) and remembers imported packs in an app-wide list file
## (default [constant DEFAULT_LIST_PATH]) so they are loaded again at the next start. Packs
## can be reloaded from disk or removed; both rebuild the registry from its base terrains
## ([member base_loader]) plus the remaining packs in load order, so re-skins are undone
## exactly. No UI.

const DEFAULT_LIST_PATH: String = "user://sprite_packs.json"

## State of a pack folder in this session.
enum Status { LOADED, MISSING, FAILED, NOT_LOADED }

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


## Result of [method import_folder] and [method reload].
class ImportResult:
	extends RefCounted
	var pack: SpritePack
	## Null if the pack failed to load.
	var changes: TerrainRegistry.PackChanges


## One row of [method pack_infos].
class PackInfo:
	extends RefCounted
	var path: String = ""
	## Pack name if it loaded, else the folder name.
	var name: String = ""
	var status: Status = Status.NOT_LOADED
	## Why it isn't loaded (MISSING / FAILED); empty otherwise.
	var error: String = ""
	## Terrains the pack defines or re-skins (0 unless loaded).
	var terrain_count: int = 0
	## In the app-wide list (loads at startup).
	var remembered: bool = false
	## Listed in the map passed to [method pack_infos].
	var in_map: bool = false


## Refills an empty registry with the terrains packs are applied on top of (the starter
## terrains and terrain folders). Called with the registry when it is rebuilt.
var base_loader: Callable = func(_registry: TerrainRegistry) -> void: pass

var _registry: TerrainRegistry
var _list_path: String
## Remembered pack folders (absolute), in import order.
var _remembered: Array[String] = []
## Folders applied to the registry this session, in load order.
var _loaded: Array[String] = []
## Loaded packs by folder (re-applied on rebuild without reading the disk again).
var _packs: Dictionary[String, SpritePack] = {}
## Folders whose last load failed: folder → status and message.
var _problems: Dictionary[String, Array] = {}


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
		var pack: SpritePack = _load(path)
		if not pack.ok():
			if _problems[path][0] == Status.MISSING:
				report.missing.append(path)
			else:
				report.failed.append(pack.error)
			continue
		_registry.apply_pack(pack)
		_loaded.append(path)
		report.changed = true
		for warning: String in pack.warnings:
			report.warnings.append("%s: %s" % [pack.name, warning])
	return report


## Loads folder [param path] as a pack, applies it and remembers it. Importing a loaded
## folder again reloads it from disk (see [method reload]). Returns the pack (check
## [method SpritePack.ok]); on success [code]changes[/code] holds what it changed.
func import_folder(path: String) -> ImportResult:
	var normalized: String = _normalize(path)
	var result: ImportResult
	if _loaded.has(normalized):
		result = reload(normalized)
	else:
		result = ImportResult.new()
		result.pack = _load(normalized)
		if result.pack.ok():
			result.changes = _registry.apply_pack(result.pack)
			_loaded.append(normalized)
	if result.pack.ok() and not _remembered.has(normalized):
		_remembered.append(normalized)
		_write_list()
	return result


## Reads folder [param path] from disk again and rebuilds the registry, so edited, added or
## deleted sprites show up. A loaded pack keeps its place in the load order; one that isn't
## loaded (missing or failed before) is applied last if it now loads. If the reload fails,
## a loaded pack is unloaded. Does not change the remembered list.
func reload(path: String) -> ImportResult:
	var normalized: String = _normalize(path)
	var result := ImportResult.new()
	result.pack = _load(normalized)
	if not result.pack.ok():
		if _loaded.has(normalized):
			_loaded.erase(normalized)
			_rebuild()
		return result
	if not _loaded.has(normalized):
		_loaded.append(normalized)
	result.changes = _rebuild(normalized)
	return result


## Removes folder [param path]: forgets it and unloads it, rebuilding the registry without
## it (its new terrains leave the palette, its re-skins are undone). Returns false if it was
## neither remembered nor loaded.
func remove(path: String) -> bool:
	var normalized: String = _normalize(path)
	var was_loaded: bool = _loaded.has(normalized)
	var was_remembered: bool = forget(normalized)
	_problems.erase(normalized)
	if was_loaded:
		_loaded.erase(normalized)
		_packs.erase(normalized)
		_rebuild()
	return was_loaded or was_remembered


## Forgets folder [param path] (it won't load at the next start) without unloading it.
## Returns false if it wasn't remembered.
func forget(path: String) -> bool:
	var normalized: String = _normalize(path)
	if not _remembered.has(normalized):
		return false
	_remembered.erase(normalized)
	_write_list()
	return true


## Describes the remembered packs, then [param map_packs] not remembered, then any other
## loaded packs, for a pack list.
func pack_infos(map_packs: Array[String] = []) -> Array[PackInfo]:
	var normalized_map: Array[String] = []
	for raw: String in map_packs:
		normalized_map.append(_normalize(raw))
	var order: Array[String] = _remembered.duplicate()
	for path: String in normalized_map + _loaded:
		if not order.has(path):
			order.append(path)
	var infos: Array[PackInfo] = []
	for path: String in order:
		var info := PackInfo.new()
		info.path = path
		info.name = path.get_file()
		info.remembered = _remembered.has(path)
		info.in_map = normalized_map.has(path)
		if _loaded.has(path):
			info.status = Status.LOADED
			info.name = _packs[path].name
			info.terrain_count = _packs[path].entries.size()
		elif _problems.has(path):
			info.status = _problems[path][0]
			info.error = _problems[path][1]
		infos.append(info)
	return infos


## Reads a pack and caches it (on success) or records why it failed.
func _load(path: String) -> SpritePack:
	var pack: SpritePack = SpritePack.load_folder(path)
	if pack.ok():
		_packs[path] = pack
		_problems.erase(path)
	else:
		var missing: bool = not DirAccess.dir_exists_absolute(path)
		_problems[path] = [Status.MISSING if missing else Status.FAILED, pack.error]
		_packs.erase(path)
	return pack


## Clears the registry, refills its base terrains and re-applies the loaded packs in order.
## Returns the changes made by pack [param report_path], if given.
func _rebuild(report_path: String = "") -> TerrainRegistry.PackChanges:
	var changes: TerrainRegistry.PackChanges = null
	_registry.clear()
	base_loader.call(_registry)
	for path: String in _loaded:
		var applied: TerrainRegistry.PackChanges = _registry.apply_pack(_packs[path])
		if path == report_path:
			changes = applied
	return changes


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
