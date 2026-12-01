class_name SpritePackDialog
extends AcceptDialog
## "Sprite packs" manager: lists the remembered packs and the current map's packs with
## their status, and asks for Import / Reload / Remove through signals. It shows rows given
## by [method set_packs] and changes nothing itself; the composition root does the work and
## calls [method set_packs] again.

signal import_requested
signal reload_requested(path: String)
## Emitted after the user confirmed removing the pack in folder [param path].
signal remove_requested(path: String)

enum Column { NAME, TERRAINS, USED_BY, STATUS }

const COLUMN_TITLES: Dictionary[Column, String] = {
	Column.NAME: "Pack",
	Column.TERRAINS: "Terrains",
	Column.USED_BY: "Used by",
	Column.STATUS: "Status",
}
const MIN_SIZE: Vector2i = Vector2i(640, 360)
const ERROR_COLOR: Color = Color(1.0, 0.45, 0.4)
const EMPTY_TEXT: String = "No sprite packs yet. Use Import… to add a folder of terrain sprites."

var _tree: Tree
var _path_label: Label
var _empty_label: Label
var _import_button: Button
var _reload_button: Button
var _remove_button: Button
var _confirm_dialog: ConfirmationDialog
## Folder waiting for the remove confirmation.
var _pending_remove: String = ""


func _ready() -> void:
	title = "Sprite packs"
	ok_button_text = "Close"
	min_size = MIN_SIZE
	var rows := VBoxContainer.new()
	add_child(rows)

	_tree = Tree.new()
	_tree.columns = COLUMN_TITLES.size()
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for column: Column in COLUMN_TITLES:
		_tree.set_column_title(column, COLUMN_TITLES[column])
		_tree.set_column_expand(column, column == Column.NAME or column == Column.STATUS)
	_tree.item_selected.connect(_update_selection)
	rows.add_child(_tree)

	_empty_label = Label.new()
	_empty_label.text = EMPTY_TEXT
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_empty_label)

	_path_label = Label.new()
	_path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_path_label.clip_text = true
	rows.add_child(_path_label)

	var buttons := HBoxContainer.new()
	rows.add_child(buttons)
	_import_button = _add_button(buttons, "Import…", "Add a folder of terrain sprites (File → Import Sprite Pack…).")
	_import_button.pressed.connect(func() -> void: import_requested.emit())
	_reload_button = _add_button(buttons, "Reload",
		"Read the selected pack from disk again (picks up edited, added or deleted sprites).")
	_reload_button.pressed.connect(func() -> void: reload_requested.emit(selected_path()))
	_remove_button = _add_button(buttons, "Remove…",
		"Forget the selected pack and remove it from this map. Hexes using its terrains keep their data.")
	_remove_button.pressed.connect(func() -> void: ask_remove(selected_path()))

	_confirm_dialog = ConfirmationDialog.new()
	_confirm_dialog.title = "Remove sprite pack"
	_confirm_dialog.ok_button_text = "Remove"
	_confirm_dialog.dialog_autowrap = true
	_confirm_dialog.min_size = Vector2i(420, 0)
	_confirm_dialog.confirmed.connect(_on_remove_confirmed)
	_confirm_dialog.canceled.connect(func() -> void: _pending_remove = "")
	add_child(_confirm_dialog)
	_update_selection()


## Shows [param infos] (from [method SpritePackLibrary.pack_infos]), keeping the selected
## folder selected if it is still listed.
func set_packs(infos: Array[SpritePackLibrary.PackInfo]) -> void:
	var keep: String = selected_path()
	_tree.clear()
	var root: TreeItem = _tree.create_item()
	for info: SpritePackLibrary.PackInfo in infos:
		var item: TreeItem = _tree.create_item(root)
		item.set_metadata(Column.NAME, info.path)
		item.set_text(Column.NAME, info.name)
		item.set_text(Column.TERRAINS, str(info.terrain_count) if info.status == SpritePackLibrary.Status.LOADED else "–")
		item.set_text(Column.USED_BY, _used_by_text(info))
		item.set_text(Column.STATUS, _status_text(info))
		if info.status == SpritePackLibrary.Status.MISSING or info.status == SpritePackLibrary.Status.FAILED:
			item.set_custom_color(Column.STATUS, ERROR_COLOR)
		for column: Column in COLUMN_TITLES:
			item.set_tooltip_text(column, info.path if info.error.is_empty() else "%s\n%s" % [info.path, info.error])
		if info.path == keep:
			item.select(Column.NAME)
	_empty_label.visible = infos.is_empty()
	_update_selection()


## Returns the number of listed packs.
func row_count() -> int:
	var root: TreeItem = _tree.get_root()
	return 0 if root == null else root.get_child_count()


## Returns the text of [param column] in row [param row].
func row_text(row: int, column: Column) -> String:
	return _tree.get_root().get_child(row).get_text(column)


## Selects the row for folder [param path]; returns false if it isn't listed.
func select_path(path: String) -> bool:
	var root: TreeItem = _tree.get_root()
	if root != null:
		for item: TreeItem in root.get_children():
			if item.get_metadata(Column.NAME) == path:
				item.select(Column.NAME)
				_update_selection()
				return true
	return false


## Returns the selected pack's folder, or "" if none is selected.
func selected_path() -> String:
	var item: TreeItem = _tree.get_selected() if _tree != null else null
	return "" if item == null else item.get_metadata(Column.NAME)


## Asks to confirm removing the pack in folder [param path].
func ask_remove(path: String) -> void:
	if path.is_empty():
		return
	_pending_remove = path
	_confirm_dialog.dialog_text = ("Remove the sprite pack \"%s\"?\n\nIt won't load at startup any more and is " +
		"removed from this map. Its terrains leave the palette and re-skinned terrains get their " +
		"previous sprites back. Hexes using its terrains keep their data and show placeholders. " +
		"The folder on disk is not touched.") % path.get_file()
	_confirm_dialog.popup_centered()


## Returns the remove confirmation dialog.
func get_confirm_dialog() -> ConfirmationDialog:
	return _confirm_dialog


## Returns the button with text [param text] ("Import…", "Reload", "Remove…"), or null.
func get_button(text: String) -> Button:
	for button: Button in [_import_button, _reload_button, _remove_button]:
		if button.text == text:
			return button
	return null


func _on_remove_confirmed() -> void:
	var path: String = _pending_remove
	_pending_remove = ""
	if not path.is_empty():
		remove_requested.emit(path)


func _update_selection() -> void:
	var path: String = selected_path()
	_reload_button.disabled = path.is_empty()
	_remove_button.disabled = path.is_empty()
	_path_label.text = path
	_path_label.tooltip_text = path


func _add_button(parent: HBoxContainer, text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	parent.add_child(button)
	return button


func _used_by_text(info: SpritePackLibrary.PackInfo) -> String:
	var users: Array[String] = []
	if info.remembered:
		users.append("Library")
	if info.in_map:
		users.append("This map")
	return ", ".join(users) if not users.is_empty() else "This session"


func _status_text(info: SpritePackLibrary.PackInfo) -> String:
	match info.status:
		SpritePackLibrary.Status.LOADED:
			return "Loaded"
		SpritePackLibrary.Status.MISSING:
			return "Folder not found"
		SpritePackLibrary.Status.FAILED:
			return "Error: %s" % info.error
	return "Not loaded"
