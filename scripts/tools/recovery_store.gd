class_name RecoveryStore
extends RefCounted
## The recovery files of unsaved maps in one folder. Each running editor (a session) keeps at
## most one: the map as a normal project file plus a small info file naming the file the map
## belongs to. The session rewrites its info file every few seconds ([method write_info]), so
## a recovery file whose info file is old was left behind by an editor that crashed or was
## killed ([method find_abandoned]). No UI.

const INFO_EXTENSION: String = "json"
const TEMP_EXTENSION: String = "tmp"
const PATH_KEY: String = "path"

## A recovery file left behind by a session that is no longer running.
class Entry:
	extends RefCounted
	## The recovered map (a project file).
	var map_path: String = ""
	## Project file the map was opened from or last saved to; empty if it never was.
	var original_path: String = ""
	## When the recovery file was written (Unix time).
	var saved_at: int = 0

	## Returns true if the original file was saved again after this recovery file was written,
	## so saving the recovered map over it would lose newer work.
	func is_older_than_original() -> bool:
		return not original_path.is_empty() and FileAccess.file_exists(original_path) \
			and FileAccess.get_modified_time(original_path) > saved_at


## Seconds without a [method write_info] after which a session counts as gone.
var stale_seconds: int = 10

var _folder: String
var _session: String


## Uses [param folder] (created when first needed). [param session] identifies this editor;
## leave it empty for a new unique one.
func _init(folder: String, session: String = "") -> void:
	_folder = ProjectSettings.globalize_path(folder)
	_session = session
	if _session.is_empty():
		_session = "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), randi()]


## Returns the path of this session's recovery file.
func map_path() -> String:
	return _folder.path_join(_session + "." + MapSerializer.FILE_EXTENSION)


## Says that this session is running and that its map belongs to [param original_path] (empty
## if it was never saved). Returns "" or an error message.
func write_info(original_path: String) -> String:
	var error: Error = DirAccess.make_dir_recursive_absolute(_folder)
	if error != OK:
		return "Could not create \"%s\": %s" % [_folder, error_string(error)]
	var path: String = _info_path(map_path())
	var temp_path: String = path + "." + TEMP_EXTENSION
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return "Could not write \"%s\": %s" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(JSON.stringify({PATH_KEY: original_path}))
	file.close()
	error = DirAccess.rename_absolute(temp_path, path)
	return "" if error == OK else "Could not write \"%s\": %s" % [path, error_string(error)]


## Deletes this session's files.
func remove_own() -> void:
	_remove_files(map_path())


## Deletes the files of [param entry].
func remove(entry: Entry) -> void:
	_remove_files(entry.map_path)


## Returns the recovery files of sessions that are gone, newest first.
func find_abandoned() -> Array[Entry]:
	var result: Array[Entry] = []
	for path: String in _other_maps():
		if _is_running(path):
			continue
		var entry := Entry.new()
		entry.map_path = path
		entry.original_path = _read_original_path(path)
		entry.saved_at = FileAccess.get_modified_time(path)
		result.append(entry)
	result.sort_custom(func(a: Entry, b: Entry) -> bool: return a.saved_at > b.saved_at)
	return result


## Returns true if another session's recovery file looks in use. After a crash that is also
## true for the first [member stale_seconds].
func has_running_others() -> bool:
	return _other_maps().any(_is_running)


func _other_maps() -> Array[String]:
	var result: Array[String] = []
	if not DirAccess.dir_exists_absolute(_folder):
		return result
	for file_name: String in DirAccess.get_files_at(_folder):
		var path: String = _folder.path_join(file_name)
		if file_name.get_extension() == MapSerializer.FILE_EXTENSION and path != map_path():
			result.append(path)
	return result


func _is_running(path: String) -> bool:
	var info: String = _info_path(path)
	var last_sign: int = FileAccess.get_modified_time(info if FileAccess.file_exists(info) else path)
	return absi(int(Time.get_unix_time_from_system()) - last_sign) <= stale_seconds


func _read_original_path(path: String) -> String:
	var info: String = _info_path(path)
	if not FileAccess.file_exists(info):
		return ""
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(info)) != OK or not json.data is Dictionary:
		return ""
	var original: Variant = (json.data as Dictionary).get(PATH_KEY)
	return original if original is String else ""


func _remove_files(path: String) -> void:
	for file: String in [path, _info_path(path)]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


static func _info_path(path: String) -> String:
	return path.get_basename() + "." + INFO_EXTENSION
