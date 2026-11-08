class_name TopBar
extends PanelContainer
## Top menu bar: the File menu (New / Open / Save / Save As / Export PNG / Quit) and the document title.
## Menu shortcuts come from the InputMap actions in [constant ITEM_ACTIONS]; the menu button
## handles them, so they work whenever the bar is visible.

signal new_requested
signal open_requested
signal save_requested
signal save_as_requested
signal export_png_requested
signal quit_requested

enum FileItem { NEW, OPEN, SAVE, SAVE_AS, EXPORT_PNG, QUIT }

## Items preceded by a separator.
const SEPARATED_ITEMS: Array[FileItem] = [FileItem.EXPORT_PNG, FileItem.QUIT]

const ITEM_LABELS: Dictionary[FileItem, String] = {
	FileItem.NEW: "New",
	FileItem.OPEN: "Open…",
	FileItem.SAVE: "Save",
	FileItem.SAVE_AS: "Save As…",
	FileItem.EXPORT_PNG: "Export PNG…",
	FileItem.QUIT: "Quit",
}
const ITEM_ACTIONS: Dictionary[FileItem, StringName] = {
	FileItem.NEW: &"file_new",
	FileItem.OPEN: &"file_open",
	FileItem.SAVE: &"file_save",
	FileItem.SAVE_AS: &"file_save_as",
	FileItem.EXPORT_PNG: &"file_export_png",
	FileItem.QUIT: &"file_quit",
}

@onready var _file_menu: MenuButton = %FileMenu
@onready var _title_label: Label = %TitleLabel


func _ready() -> void:
	var popup: PopupMenu = _file_menu.get_popup()
	popup.clear()
	for item: FileItem in ITEM_LABELS:
		if SEPARATED_ITEMS.has(item):
			popup.add_separator()
		popup.add_item(ITEM_LABELS[item], item)
		var action: StringName = ITEM_ACTIONS[item]
		if InputMap.has_action(action):
			var shortcut := Shortcut.new()
			shortcut.events = InputMap.action_get_events(action)
			popup.set_item_shortcut(popup.get_item_index(item), shortcut)
	popup.id_pressed.connect(press_item)


## Shows [param text] (the document name) in the bar.
func set_title(text: String) -> void:
	_title_label.text = text


## Returns the shown document title.
func get_title() -> String:
	return _title_label.text


## Returns the File menu's popup.
func get_file_popup() -> PopupMenu:
	return _file_menu.get_popup()


## Acts as if File menu item [param item] was chosen.
func press_item(item: int) -> void:
	match item:
		FileItem.NEW:
			new_requested.emit()
		FileItem.OPEN:
			open_requested.emit()
		FileItem.SAVE:
			save_requested.emit()
		FileItem.SAVE_AS:
			save_as_requested.emit()
		FileItem.EXPORT_PNG:
			export_png_requested.emit()
		FileItem.QUIT:
			quit_requested.emit()
