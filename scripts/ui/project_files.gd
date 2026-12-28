class_name ProjectFiles
extends Node
## The project file workflow: Open / Save / Save As dialogs, the "save changes?" prompt
## before an action would discard unsaved work, and error/warning messages. It owns the
## [MapDocument]; the composition root applies opened maps (see [signal map_opened]).

## Emitted when a file was read successfully; the listener replaces the current map with
## [code]result.map[/code] and attaches it to [member document].
signal map_opened(result: MapSerializer.LoadResult, path: String)
## Emitted when the user picked a sprite pack folder to import.
signal sprite_pack_folder_selected(path: String)

const FILE_FILTER: String = "*.%s ; Hexmer maps" % MapSerializer.FILE_EXTENSION
const DIALOG_SIZE: Vector2i = Vector2i(720, 480)
const MESSAGE_SIZE: Vector2i = Vector2i(420, 160)
const DISCARD_ACTION: StringName = &"discard"
## Folder (next to the project, or next to the executable in exported builds) where
## untitled maps are saved and PNGs exported by default. Git-ignored.
const MAPS_FOLDER: String = "maps"

var document := MapDocument.new()
## Returns the editor state ([Dictionary]) saved alongside the map, e.g. the camera.
var editor_state_provider: Callable = func() -> Dictionary: return {}

var _open_dialog: FileDialog
var _save_dialog: FileDialog
var _pack_dialog: FileDialog
var _unsaved_dialog: ConfirmationDialog
var _message_dialog: AcceptDialog
## Action waiting on the unsaved-changes prompt.
var _pending: Callable = Callable()
## Action to run after the Save As dialog saves successfully.
var _after_save: Callable = Callable()


func _ready() -> void:
	_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Open map")
	_open_dialog.file_selected.connect(open_path)
	_save_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save map as")
	_save_dialog.file_selected.connect(_on_save_path_selected)
	_save_dialog.canceled.connect(func() -> void: _after_save = Callable())
	_pack_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_DIR, "Import sprite pack folder")
	_pack_dialog.filters = PackedStringArray()
	_pack_dialog.dir_selected.connect(func(path: String) -> void: sprite_pack_folder_selected.emit(path))

	_unsaved_dialog = ConfirmationDialog.new()
	_unsaved_dialog.title = "Unsaved changes"
	_unsaved_dialog.ok_button_text = "Save"
	_unsaved_dialog.add_button("Don't save", true, DISCARD_ACTION)
	_unsaved_dialog.confirmed.connect(_on_unsaved_save)
	_unsaved_dialog.custom_action.connect(_on_unsaved_custom_action)
	_unsaved_dialog.canceled.connect(func() -> void: _pending = Callable())
	add_child(_unsaved_dialog)

	_message_dialog = AcceptDialog.new()
	_message_dialog.dialog_autowrap = true
	add_child(_message_dialog)


## Runs [param action] now if there are no unsaved changes; otherwise asks whether to save
## first ("Save" / "Don't save" / "Cancel"). [param doing] completes "before ...?", e.g.
## "opening another map".
func guard(action: Callable, doing: String) -> void:
	if not document.is_dirty:
		action.call()
		return
	_pending = action
	_unsaved_dialog.dialog_text = "Save changes to \"%s\" before %s?" % [document.display_name(), doing]
	_unsaved_dialog.popup_centered()


## Shows the Open dialog, after the unsaved-changes prompt if needed.
func request_open() -> void:
	guard(_show_open_dialog, "opening another map")


## Saves to the current file, or asks for one if the map was never saved.
func save() -> void:
	if document.has_path():
		save_to(document.path)
	else:
		save_as()


## Asks for a file name and saves there; then runs [param then] if given.
func save_as(then: Callable = Callable()) -> void:
	_after_save = then
	var start: String = _start_dir()
	if not start.is_empty():
		_save_dialog.current_dir = start
	_save_dialog.current_file = document.display_name().get_basename() + "." + MapSerializer.FILE_EXTENSION
	_save_dialog.popup_centered(DIALOG_SIZE)


## Saves the map to [param path] (adding the extension if missing). Shows an error and
## returns false on failure.
func save_to(path: String) -> bool:
	if path.get_extension().to_lower() != MapSerializer.FILE_EXTENSION:
		path += "." + MapSerializer.FILE_EXTENSION
	var editor_state: Dictionary = editor_state_provider.call()
	var error: String = MapSerializer.save_file(path, document.map, editor_state)
	if not error.is_empty():
		show_message("Could not save map", error)
		return false
	document.mark_saved(path)
	return true


## Reads [param path] and emits [signal map_opened]. Shows an error and returns false if
## the file can't be loaded; the current map is then left untouched.
func open_path(path: String) -> bool:
	var result: MapSerializer.LoadResult = MapSerializer.load_file(path)
	if not result.ok():
		show_message("Could not open map", result.error)
		return false
	map_opened.emit(result, path)
	return true


## Returns the absolute path of the default maps folder ([constant MAPS_FOLDER]), creating
## it if needed, or "" if it can't be created.
static func maps_dir() -> String:
	var base: String
	if OS.has_feature("editor"):
		base = ProjectSettings.globalize_path("res://")
	else:
		base = OS.get_executable_path().get_base_dir()
	var path: String = base.path_join(MAPS_FOLDER).simplify_path()
	if not DirAccess.dir_exists_absolute(path) and DirAccess.make_dir_recursive_absolute(path) != OK:
		return ""
	return path


## Shows the folder dialog for importing a sprite pack (emits [signal sprite_pack_folder_selected]).
func request_import_pack() -> void:
	if document.has_path() and _pack_dialog.current_dir.is_empty():
		_pack_dialog.current_dir = document.path.get_base_dir()
	_pack_dialog.popup_centered(DIALOG_SIZE)


## Returns the sprite pack folder dialog.
func get_pack_dialog() -> FileDialog:
	return _pack_dialog


## Shows a message box.
func show_message(title: String, text: String) -> void:
	_message_dialog.title = title
	_message_dialog.dialog_text = text
	_message_dialog.popup_centered(MESSAGE_SIZE)


## Returns the message box (for tests and callers that want to inspect it).
func get_message_dialog() -> AcceptDialog:
	return _message_dialog


## Returns the unsaved-changes prompt.
func get_unsaved_dialog() -> ConfirmationDialog:
	return _unsaved_dialog


## Returns the Save As dialog.
func get_save_dialog() -> FileDialog:
	return _save_dialog


## Answers the unsaved-changes prompt as if a button were pressed: "save", "discard" or
## "cancel".
func answer_unsaved_prompt(answer: String) -> void:
	_resolve_unsaved(answer)


func _make_file_dialog(mode: FileDialog.FileMode, title: String) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = title
	dialog.filters = PackedStringArray([FILE_FILTER])
	dialog.use_native_dialog = true
	add_child(dialog)
	return dialog


func _show_open_dialog() -> void:
	var start: String = _start_dir()
	if not start.is_empty():
		_open_dialog.current_dir = start
	_open_dialog.popup_centered(DIALOG_SIZE)


## Folder the Open / Save As dialogs start in: the map's own folder, or the maps folder for
## an untitled map ("" leaves the dialog where it was).
func _start_dir() -> String:
	return document.path.get_base_dir() if document.has_path() else maps_dir()


func _on_save_path_selected(path: String) -> void:
	var then: Callable = _after_save
	_after_save = Callable()
	if save_to(path) and then.is_valid():
		then.call()


func _on_unsaved_save() -> void:
	_resolve_unsaved("save")


func _on_unsaved_custom_action(action_name: StringName) -> void:
	if action_name == DISCARD_ACTION:
		_resolve_unsaved("discard")


## Takes the pending action before hiding the prompt (hiding may emit [signal
## AcceptDialog.canceled], which clears it), then saves first, runs it, or drops it.
func _resolve_unsaved(answer: String) -> void:
	var action: Callable = _pending
	_pending = Callable()
	if _unsaved_dialog.visible:
		_unsaved_dialog.hide()
	if not action.is_valid():
		return
	match answer:
		"save":
			if not document.has_path():
				save_as(action)
			elif save_to(document.path):
				action.call()
		"discard":
			action.call()
