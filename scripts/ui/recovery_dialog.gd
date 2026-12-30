class_name RecoveryDialog
extends ConfirmationDialog
## Lists maps left behind by a crash, to recover one, delete some, or decide later (they are
## then offered again at the next start). Changes nothing itself: it emits requests.

signal recover_requested(entry: RecoveryStore.Entry)
## Emitted after the user confirmed deleting [param entry].
signal delete_requested(entry: RecoveryStore.Entry)

const DIALOG_SIZE: Vector2i = Vector2i(560, 300)
const CONFIRM_SIZE: Vector2i = Vector2i(380, 120)
## Broken by hand: an autowrapping label makes the window too tall when it first opens.
const INTRO: String = "Hexmer closed before these maps were saved.\n" \
	+ "Recover one to go on working on it.\nIts project file only changes when you save."
const SECONDS_PER_MINUTE: int = 60

var _entries: Array[RecoveryStore.Entry] = []
var _list: ItemList
var _delete_button: Button
var _confirm_dialog: ConfirmationDialog


func _init() -> void:
	title = "Recover unsaved maps"
	ok_button_text = "Recover"
	cancel_button_text = "Not now"
	visible = false


func _ready() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	var intro := Label.new()
	intro.text = INTRO
	box.add_child(intro)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_activated.connect(func(_index: int) -> void: _recover())
	box.add_child(_list)
	_delete_button = add_button("Delete…", true)
	_delete_button.pressed.connect(_ask_delete)
	confirmed.connect(_recover)
	_confirm_dialog = ConfirmationDialog.new()
	_confirm_dialog.title = "Delete recovered map"
	_confirm_dialog.ok_button_text = "Delete"
	_confirm_dialog.dialog_autowrap = true
	_confirm_dialog.confirmed.connect(_delete_selected)
	add_child(_confirm_dialog)


## Shows [param entries], with the first selected.
func open_for(entries: Array[RecoveryStore.Entry]) -> void:
	_entries = entries.duplicate()
	_refresh()
	popup_centered(DIALOG_SIZE)


## Returns the list of maps.
func get_list() -> ItemList:
	return _list


## Returns the "really delete?" prompt.
func get_confirm_dialog() -> ConfirmationDialog:
	return _confirm_dialog


## Returns the Delete button.
func get_delete_button() -> Button:
	return _delete_button


## Returns the text shown for [param entry]: its name, when the copy was made (local time)
## and its folder.
static func describe(entry: RecoveryStore.Entry) -> String:
	var bias: int = Time.get_time_zone_from_system()["bias"]
	var time: String = Time.get_datetime_string_from_unix_time(entry.saved_at + bias * SECONDS_PER_MINUTE, true)
	if entry.original_path.is_empty():
		return "%s (never saved), %s" % [MapDocument.UNTITLED, time]
	return "%s, %s, in %s" % [entry.original_path.get_file(), time, entry.original_path.get_base_dir()]


func _refresh() -> void:
	_list.clear()
	for entry: RecoveryStore.Entry in _entries:
		_list.add_item(describe(entry))
	if not _entries.is_empty():
		_list.select(0)


func _selected() -> RecoveryStore.Entry:
	var selected: PackedInt32Array = _list.get_selected_items()
	return null if selected.is_empty() else _entries[selected[0]]


func _recover() -> void:
	var entry: RecoveryStore.Entry = _selected()
	hide()
	if entry != null:
		recover_requested.emit(entry)


func _ask_delete() -> void:
	var entry: RecoveryStore.Entry = _selected()
	if entry == null:
		return
	_confirm_dialog.dialog_text = "Delete the unsaved changes of this map for good?\n%s" % describe(entry)
	_confirm_dialog.popup_centered(CONFIRM_SIZE)


func _delete_selected() -> void:
	var entry: RecoveryStore.Entry = _selected()
	if entry == null:
		return
	_entries.erase(entry)
	delete_requested.emit(entry)
	_refresh()
	if _entries.is_empty():
		hide()
