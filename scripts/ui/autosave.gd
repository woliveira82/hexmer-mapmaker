class_name Autosave
extends Node
## Keeps a recovery copy of the open map while it has unsaved changes, and offers copies left
## behind by a crash. The project file itself is never written. Copies are written on a
## [Thread] from a snapshot, so editing goes on. Saving, replacing the map or quitting normally
## deletes the copy; after a crash it stays (see [RecoveryStore]).

## Emitted when there are abandoned recovery files to offer.
signal recovery_found(entries: Array[RecoveryStore.Entry])
## Emitted when a recovery copy can't be written; once per session, although it keeps trying.
signal failed(error: String)

## Seconds between recovery copies (written only if the map changed).
@export var interval_seconds: float = 30.0
## Seconds between signs of life in the recovery folder; well below
## [member RecoveryStore.stale_seconds].
@export var heartbeat_seconds: float = 2.0
@export var folder: String = "user://autosave"

## Returns false while recovery files should not be offered yet, e.g. a dialog is open.
var can_offer: Callable = func() -> bool: return true

var _store: RecoveryStore
var _document: MapDocument
var _editor_state_provider: Callable
var _thread: Thread
var _progress: JobProgress
## [member MapDocument.revision] in the running / last finished copy.
var _writing_revision: int = -1
var _written_revision: int = -1
## True while this session has, or is writing, a recovery copy.
var _is_active: bool = false
## A copy should be written as soon as the running job ends.
var _is_due: bool = false
## Recovered file the current map came from; deleted once the map has a copy of its own.
var _adopted: RecoveryStore.Entry
var _has_failed: bool = false
var _offer: Array[RecoveryStore.Entry] = []


func _ready() -> void:
	_store = RecoveryStore.new(folder)
	set_process(false)


## Starts protecting [param document]; [param editor_state_provider] returns the editor state
## to store with it. Then looks for abandoned recovery files.
func start(document: MapDocument, editor_state_provider: Callable) -> void:
	_document = document
	_editor_state_provider = editor_state_provider
	_document.changed.connect(_on_document_changed)
	_add_timer(interval_seconds, save_if_changed)
	_add_timer(heartbeat_seconds, _on_heartbeat)
	_check_abandoned.call_deferred()
	if _store.has_running_others():
		# Another open editor, or one that crashed seconds ago: only time tells.
		get_tree().create_timer(_store.stale_seconds + 1.0).timeout.connect(_check_abandoned)


## Returns the recovery folder's files.
func get_store() -> RecoveryStore:
	return _store


## Returns true while a copy is being written.
func is_writing() -> bool:
	return _thread != null


## Writes a recovery copy now if the map changed since the last one (or the copy is gone).
func save_if_changed() -> void:
	if not _document.is_dirty:
		return
	if _thread != null:
		return
	if _document.revision == _written_revision and FileAccess.file_exists(_store.map_path()):
		return
	_is_due = false
	_is_active = true
	var error: String = _store.write_info(_document.path)
	if not error.is_empty():
		_report_failure(error)
		return
	_writing_revision = _document.revision
	_progress = JobProgress.new()
	_thread = Thread.new()
	_thread.start(_write.bind(
		_store.map_path(), _document.map.snapshot(), _editor_state_provider.call(),
		MapCell.terrain_ids(), _progress))
	set_process(true)


## Call after opening the map recovered from [param entry] (and marking it unsaved): writes
## this session's own copy, then deletes the old one.
func adopt(entry: RecoveryStore.Entry) -> void:
	_adopted = entry
	_is_due = true
	if _thread == null:
		save_if_changed()


func _process(_delta: float) -> void:
	if _thread != null and not _thread.is_alive():
		_finish_job()
	if _thread == null:
		set_process(false)
		if _is_due:
			save_if_changed()


func _exit_tree() -> void:
	# A normal exit: the user has saved or chosen not to.
	if _document != null:
		_discard()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## Runs on the thread; touches only its arguments.
static func _write(
		path: String, map: MapData, editor_state: Dictionary, terrain_ids: Array[StringName],
		progress: JobProgress) -> String:
	return MapSerializer.save_file(path, map, editor_state, terrain_ids, progress)


func _finish_job() -> void:
	var error: String = _thread.wait_to_finish()
	_thread = null
	if _progress.is_cancelled():
		return
	if not error.is_empty():
		_report_failure(error)
		return
	_written_revision = _writing_revision
	_drop_adopted()


## Drops this session's copy: the map was saved, or given up on purpose.
func _discard() -> void:
	_is_due = false
	_written_revision = -1
	if _thread != null:
		_progress.cancel()
		if not _progress.is_cancelled():
			# Too late to cancel: it is just moving the file into place.
			_thread.wait_to_finish()
			_thread = null
	if _is_active:
		_store.remove_own()
		_is_active = false
	_drop_adopted()


func _drop_adopted() -> void:
	if _adopted != null:
		_store.remove(_adopted)
		_adopted = null


func _on_document_changed() -> void:
	if not _document.is_dirty:
		_discard()


func _on_heartbeat() -> void:
	if _is_active:
		_store.write_info(_document.path)
	_try_offer()


func _check_abandoned() -> void:
	_offer = _store.find_abandoned()
	_try_offer()


func _try_offer() -> void:
	if _offer.is_empty() or not can_offer.call():
		return
	var entries: Array[RecoveryStore.Entry] = _offer
	_offer = []
	recovery_found.emit(entries)


func _report_failure(error: String) -> void:
	if not _has_failed:
		_has_failed = true
		failed.emit(error)


func _add_timer(seconds: float, action: Callable) -> void:
	var timer := Timer.new()
	timer.wait_time = seconds
	timer.autostart = true
	timer.timeout.connect(action)
	add_child(timer)
