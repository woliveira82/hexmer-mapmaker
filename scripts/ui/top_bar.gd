class_name TopBar
extends PanelContainer
## Top menu bar: the File menu (New / Open / Save / Save As / Recover / Import sprite pack / Sprite packs /
## Export PNG / Quit), the Map menu
## (Generate) and the document title. Menu shortcuts come from the InputMap actions in
## [constant ITEM_ACTIONS] / [constant MAP_ITEM_ACTIONS] (items not listed there have none); the menu buttons handle them, so they
## work whenever the bar is visible.

signal new_requested
signal open_requested
signal save_requested
signal save_as_requested
signal recover_requested
signal export_png_requested
signal import_sprite_pack_requested
signal sprite_packs_requested
signal quit_requested
signal generate_requested

enum FileItem { NEW, OPEN, SAVE, SAVE_AS, EXPORT_PNG, QUIT, IMPORT_SPRITE_PACK, SPRITE_PACKS, RECOVER }
enum MapItem { GENERATE }

## Items preceded by a separator.
const SEPARATED_ITEMS: Array[FileItem] = [FileItem.IMPORT_SPRITE_PACK, FileItem.QUIT]

const ITEM_LABELS: Dictionary[FileItem, String] = {
	FileItem.NEW: "New",
	FileItem.OPEN: "Open…",
	FileItem.SAVE: "Save",
	FileItem.SAVE_AS: "Save As…",
	FileItem.RECOVER: "Recover Unsaved Maps…",
	FileItem.IMPORT_SPRITE_PACK: "Import Sprite Pack…",
	FileItem.SPRITE_PACKS: "Sprite Packs…",
	FileItem.EXPORT_PNG: "Export PNG…",
	FileItem.QUIT: "Quit",
}
const ITEM_ACTIONS: Dictionary[FileItem, StringName] = {
	FileItem.NEW: &"file_new",
	FileItem.OPEN: &"file_open",
	FileItem.SAVE: &"file_save",
	FileItem.SAVE_AS: &"file_save_as",
	FileItem.IMPORT_SPRITE_PACK: &"file_import_sprite_pack",
	FileItem.SPRITE_PACKS: &"file_sprite_packs",
	FileItem.EXPORT_PNG: &"file_export_png",
	FileItem.QUIT: &"file_quit",
}

const MAP_ITEM_LABELS: Dictionary[MapItem, String] = {
	MapItem.GENERATE: "Generate…",
}
const MAP_ITEM_ACTIONS: Dictionary[MapItem, StringName] = {
	MapItem.GENERATE: &"map_generate",
}

@onready var _file_menu: MenuButton = %FileMenu
@onready var _map_menu: MenuButton = %MapMenu
@onready var _title_label: Label = %TitleLabel


func _ready() -> void:
	_fill_menu(_file_menu.get_popup(), ITEM_LABELS, ITEM_ACTIONS, SEPARATED_ITEMS)
	_file_menu.get_popup().id_pressed.connect(press_item)
	_fill_menu(_map_menu.get_popup(), MAP_ITEM_LABELS, MAP_ITEM_ACTIONS, [])
	_map_menu.get_popup().id_pressed.connect(press_map_item)


## Shows [param text] (the document name) in the bar.
func set_title(text: String) -> void:
	_title_label.text = text


## Returns the shown document title.
func get_title() -> String:
	return _title_label.text


## Returns the Map menu's popup.
func get_map_popup() -> PopupMenu:
	return _map_menu.get_popup()


## Acts as if Map menu item [param item] was chosen.
func press_map_item(item: int) -> void:
	match item:
		MapItem.GENERATE:
			generate_requested.emit()


## Adds [param labels] (item ID → text) to [param popup], with shortcuts from the InputMap
## actions in [param actions] and a separator before the IDs in [param separated].
func _fill_menu(popup: PopupMenu, labels: Dictionary, actions: Dictionary, separated: Array) -> void:
	popup.clear()
	for item: int in labels:
		if separated.has(item):
			popup.add_separator()
		popup.add_item(labels[item], item)
		var action: StringName = actions.get(item, &"")
		if InputMap.has_action(action):
			var shortcut := Shortcut.new()
			shortcut.events = InputMap.action_get_events(action)
			popup.set_item_shortcut(popup.get_item_index(item), shortcut)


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
		FileItem.RECOVER:
			recover_requested.emit()
		FileItem.IMPORT_SPRITE_PACK:
			import_sprite_pack_requested.emit()
		FileItem.SPRITE_PACKS:
			sprite_packs_requested.emit()
		FileItem.EXPORT_PNG:
			export_png_requested.emit()
		FileItem.QUIT:
			quit_requested.emit()
