extends Node2D
## Main scene composition root: owns the map data and terrain registry, builds the map,
## wires input to the editor controller, controller signals to the highlight, panels and
## status bar, and the File menu to [ProjectFiles].

const ACTION_UNDO: StringName = &"edit_undo"
const ACTION_REDO: StringName = &"edit_redo"
## Gap between the terrain palette and the status bar below it, in pixels.
const PANEL_GAP: float = 8.0
## Most pack warnings listed in a message; the rest are counted.
const MAX_LISTED_WARNINGS: int = 8

@export_range(1, 1000) var map_width: int = 100
@export_range(1, 1000) var map_height: int = 100
@export var orientation: HexLayout.HexOrientation = HexLayout.HexOrientation.POINTY_TOP
@export var hex_size: float = 32.0
## Terrain that fills the base layer of new maps; empty leaves new maps blank.
@export var default_terrain: StringName = &"grassland"
## App-wide list of imported sprite packs (set before the scene enters the tree, e.g. in tests).
@export var sprite_pack_list_path: String = SpritePackLibrary.DEFAULT_LIST_PATH

var _registry: TerrainRegistry
var _biomes: BiomeRegistry
var _map: MapData
var _controller: EditorController
var _packs: SpritePackLibrary
## Terrain folders already loaded into [member _registry].
var _loaded_sources: Array[String] = []

@onready var _terrain_renderer: TerrainRenderer = $TerrainRenderer
@onready var _renderer: HexMapRenderer = $HexMapRenderer
@onready var _highlight: HexHighlight = $HexHighlight
@onready var _annotation_renderer: AnnotationRenderer = $AnnotationRenderer
@onready var _camera: MapCamera = $MapCamera
@onready var _status_bar: StatusBar = $UI/StatusBar
@onready var _settings_panel: MapSettingsPanel = $UI/RightColumn/MapSettingsPanel
@onready var _layer_panel: LayerPanel = $UI/RightColumn/LayerPanel
@onready var _palette: TerrainPalette = $UI/TerrainPalette
@onready var _right_column: Control = $UI/RightColumn
@onready var _top_bar: TopBar = $UI/TopBar
@onready var _files: ProjectFiles = $ProjectFiles
@onready var _export_dialog: ExportDialog = $ExportDialog
@onready var _generate_dialog: GenerateDialog = $GenerateDialog
@onready var _pack_dialog: SpritePackDialog = $SpritePackDialog
@onready var _annotation_dialog: AnnotationDialog = $AnnotationDialog
@onready var _autosave: Autosave = $Autosave
@onready var _recovery_dialog: RecoveryDialog = $RecoveryDialog


func _ready() -> void:
	_registry = TerrainRegistry.create_starter()
	_loaded_sources.append(TerrainRegistry.STARTER_TERRAIN_DIR)
	_biomes = BiomeRegistry.create_starter()
	_packs = SpritePackLibrary.new(_registry, sprite_pack_list_path)
	_packs.base_loader = _load_base_terrains
	var startup_report: SpritePackLibrary.LoadReport = _packs.load_remembered()
	# Closing the window goes through the unsaved-changes prompt (see _notification).
	get_tree().auto_accept_quit = false
	_map = _make_map()
	_controller = EditorController.new(_map, _registry)
	_controller.hovered_changed.connect(_on_hovered_changed)
	_controller.selection_changed.connect(_on_selection_changed)
	_controller.selection_preview_changed.connect(_highlight.set_preview)
	_controller.annotation_requested.connect(_on_annotation_requested)
	_annotation_dialog.annotation_submitted.connect(_controller.set_annotation)
	_camera.view_changed.connect(_on_view_changed)
	_settings_panel.settings_applied.connect(_on_settings_applied)
	_settings_panel.set_settings(map_width, map_height, orientation, hex_size)
	_connect_palette()
	_status_bar.resized.connect(_fit_side_panels)
	_fit_side_panels()
	_connect_layer_panel()
	_connect_files()
	_show_map()
	_files.document.attach(_map)
	_connect_autosave()
	if startup_report.has_problems():
		_report_packs.call_deferred("Sprite packs", startup_report)


## Replaces the map with a new grid of the given size, orientation and hex size, then fits the view.
func rebuild_map(
	p_width: int, p_height: int, p_orientation: HexLayout.HexOrientation, p_hex_size: float
) -> void:
	map_width = p_width
	map_height = p_height
	orientation = p_orientation
	hex_size = p_hex_size
	_map = _make_map()
	_controller.set_map(_map)
	_show_map()
	_files.document.attach(_map)


## Replaces the map with a new one of the current size, orientation and hex size.
func new_map() -> void:
	rebuild_map(map_width, map_height, orientation, hex_size)


## Replaces the map with [param map] loaded from [param path], restoring the camera from
## [param editor_state] (fits the map if there is none) and loading the map's terrain
## folders. Reports terrain IDs and folders that are missing (their hexes keep their data
## and show a placeholder), and loads the map's sprite packs, reporting missing ones.
func open_map(map: MapData, path: String, editor_state: Dictionary = {}, terrain_ids: Array[String] = []) -> void:
	var missing_sources: Array[String] = _load_terrain_sources(map.terrain_sources)
	var pack_report: SpritePackLibrary.LoadReport = _packs.ensure_loaded(map.sprite_packs)
	if pack_report.changed:
		_refresh_terrains()
	_map = map
	map_width = map.grid.width
	map_height = map.grid.height
	orientation = map.layout.orientation
	hex_size = map.layout.hex_size.x
	_settings_panel.set_settings(map_width, map_height, orientation, hex_size)
	_controller.set_map(_map)
	_show_map()
	_restore_camera(editor_state.get("camera"))
	_files.document.attach(_map, path)
	var unknown: Array[String] = []
	for id: String in terrain_ids:
		if not _registry.has(StringName(id)):
			unknown.append(id)
	var notes: Array[String] = []
	if not missing_sources.is_empty():
		notes.append("Terrain folders not found: %s." % ", ".join(missing_sources))
	notes.append_array(_pack_report_lines(pack_report))
	if not unknown.is_empty():
		notes.append("Unknown terrains (shown as magenta placeholders, data kept): %s." % ", ".join(unknown))
	if not notes.is_empty():
		_files.show_message("Map opened with warnings", "\n".join(notes))


## Imports the sprite pack in folder [param path]: applies it (new terrains join the
## palette, existing IDs are re-skinned), remembers it for later sessions and records it in
## the map. Reports the result or the error in a message box. Returns true on success.
func import_sprite_pack(path: String) -> bool:
	var result: SpritePackLibrary.ImportResult = _packs.import_folder(path)
	if not result.pack.ok():
		_files.show_message("Could not import sprite pack", result.pack.error)
		return false
	if not _map.sprite_packs.has(result.pack.path):
		_map.sprite_packs.append(result.pack.path)
		_files.document.mark_dirty()
	_refresh_terrains()
	_refresh_pack_dialog()
	var lines: Array[String] = ["Imported \"%s\": %d new terrains, %d re-skinned." % [
		result.pack.name, result.changes.added.size(), result.changes.reskinned.size()]]
	lines.append_array(_limited(result.pack.warnings))
	_files.show_message("Import sprite pack", "\n".join(lines))
	return true


## Reads the pack in folder [param path] from disk again and redraws. Shows an error if it
## no longer loads (it is then unloaded). Returns true on success.
func reload_sprite_pack(path: String) -> bool:
	var result: SpritePackLibrary.ImportResult = _packs.reload(path)
	_refresh_terrains()
	_refresh_pack_dialog()
	if not result.pack.ok():
		_files.show_message("Could not reload sprite pack", result.pack.error)
		return false
	return true


## Removes the pack in folder [param path]: unloads and forgets it and removes it from the
## map (an unsaved change). Hexes using its terrains keep their data.
func remove_sprite_pack(path: String) -> void:
	_packs.remove(path)
	var normalized: String = path.replace("\\", "/").simplify_path()
	if _map.sprite_packs.has(normalized):
		_map.sprite_packs.erase(normalized)
		_files.document.mark_dirty()
	_refresh_terrains()
	_refresh_pack_dialog()


## Opens the sprite pack manager.
func show_sprite_pack_dialog() -> void:
	_pack_dialog.set_packs(_packs.pack_infos(_map.sprite_packs))
	_pack_dialog.popup_centered()


## Returns the session's sprite pack library.
func get_sprite_packs() -> SpritePackLibrary:
	return _packs


## Returns the terrain registry (starter terrains plus loaded packs).
func get_registry() -> TerrainRegistry:
	return _registry


## Returns the editor state saved with the map: the camera position and zoom.
func get_editor_state() -> Dictionary:
	return {"camera": {
		"position": [_camera.position.x, _camera.position.y],
		"zoom": _camera.get_zoom_level(),
	}}


func _make_map() -> MapData:
	var layout := HexLayout.new(orientation, Vector2(hex_size, hex_size))
	var map := MapData.create_default(HexGrid.new(map_width, map_height, HexLayout.offset_type_for(orientation)), layout)
	map.terrain_sources = [TerrainRegistry.STARTER_TERRAIN_DIR]
	map.sprite_packs = _packs.loaded()
	if not default_terrain.is_empty():
		map.fill_layer(map.get_layers()[0].id, MapCell.new(default_terrain))
	return map


func _show_map() -> void:
	var grid: HexGrid = _map.grid
	var layout: HexLayout = _map.layout
	_terrain_renderer.set_map(_map, _registry)
	_renderer.set_map(grid, layout)
	_annotation_renderer.set_map(_map)
	_highlight.layout = layout
	_highlight.offset_type = grid.offset_type
	_status_bar.set_map_info(grid, layout.orientation)
	_on_selection_changed()
	_camera.map_rect = _renderer.get_map_rect()
	_camera.fit_to_map()
	_map.layers_changed.connect(_refresh_layers)
	_refresh_layers()


## Ends the side panels just above the status bar, so their lists scroll instead of running
## over it.
func _fit_side_panels() -> void:
	for panel: Control in [_palette, _right_column]:
		panel.offset_bottom = -(_status_bar.size.y + PANEL_GAP)


func _connect_palette() -> void:
	_palette.set_terrains(_registry)
	_palette.set_tool(_controller.active_tool)
	_palette.set_terrain(_controller.active_terrain)
	_palette.tool_selected.connect(func(tool: EditorController.Tool) -> void: _controller.active_tool = tool)
	_palette.terrain_selected.connect(_on_terrain_selected)
	_palette.undo_requested.connect(_controller.undo)
	_palette.redo_requested.connect(_controller.redo)
	_controller.tool_changed.connect(_palette.set_tool)
	_controller.active_terrain_changed.connect(_palette.set_terrain)
	_controller.undo_stack.changed.connect(_on_undo_stack_changed)


func _connect_layer_panel() -> void:
	_layer_panel.layer_activated.connect(func(layer_id: int) -> void: _controller.active_layer_id = layer_id)
	_layer_panel.visibility_toggled.connect(_controller.set_layer_visible)
	_layer_panel.lock_toggled.connect(_controller.set_layer_locked)
	_layer_panel.add_requested.connect(func() -> void: _controller.add_layer())
	_layer_panel.delete_requested.connect(_controller.delete_layer)
	_layer_panel.move_requested.connect(_controller.move_layer)
	_layer_panel.rename_requested.connect(_controller.rename_layer)
	_controller.active_layer_changed.connect(_on_active_layer_changed)


func _connect_files() -> void:
	_files.editor_state_provider = get_editor_state
	_files.map_opened.connect(_on_map_opened)
	_files.document.changed.connect(_on_document_changed)
	_top_bar.new_requested.connect(func() -> void: _files.guard(new_map, "creating a new map"))
	_top_bar.open_requested.connect(_files.request_open)
	_top_bar.save_requested.connect(_files.save)
	_top_bar.save_as_requested.connect(func() -> void: _files.save_as())
	_top_bar.quit_requested.connect(_request_quit)
	_top_bar.export_png_requested.connect(show_export_dialog)
	_top_bar.import_sprite_pack_requested.connect(_files.request_import_pack)
	_files.sprite_pack_folder_selected.connect(import_sprite_pack)
	_top_bar.sprite_packs_requested.connect(show_sprite_pack_dialog)
	_pack_dialog.import_requested.connect(_files.request_import_pack)
	_pack_dialog.reload_requested.connect(reload_sprite_pack)
	_pack_dialog.remove_requested.connect(remove_sprite_pack)
	_export_dialog.export_finished.connect(_on_export_finished)
	_top_bar.generate_requested.connect(show_generate_dialog)
	_generate_dialog.apply_requested.connect(_on_generation_apply)


func _connect_autosave() -> void:
	_autosave.can_offer = func() -> bool: return not _is_window_open()
	_autosave.recovery_found.connect(_show_recovery_dialog)
	_autosave.failed.connect(func(error: String) -> void:
		_files.show_message("Autosave isn't working", "Unsaved changes can't be recovered after a crash.\n%s" % error))
	_recovery_dialog.recover_requested.connect(func(entry: RecoveryStore.Entry) -> void:
		_files.guard(recover_map.bind(entry), "recovering another map"))
	_recovery_dialog.delete_requested.connect(_autosave.get_store().remove)
	_top_bar.recover_requested.connect(show_recovery_dialog)
	_autosave.start(_files.document, get_editor_state)


## Lists the maps left behind by a crash, or says that there are none.
func show_recovery_dialog() -> void:
	var entries: Array[RecoveryStore.Entry] = _autosave.get_store().find_abandoned()
	if entries.is_empty():
		_files.show_message("Recover unsaved maps", "There are no maps to recover.")
	else:
		_show_recovery_dialog(entries)


## Opens the recovery copy [param entry] as unsaved changes of its project file, or as an
## untitled map if that file was saved again since. Shows an error, keeping the copy, and
## returns false if it can't be read.
func recover_map(entry: RecoveryStore.Entry) -> bool:
	var result: MapSerializer.LoadResult = MapSerializer.load_file(entry.map_path)
	if not result.ok():
		_files.show_message("Could not recover map", result.error)
		return false
	var is_outdated: bool = entry.is_older_than_original()
	open_map(result.map, "" if is_outdated else entry.original_path, result.editor_state, result.terrain_ids)
	_files.document.mark_dirty()
	_autosave.adopt(entry)
	if is_outdated:
		_files.show_message("Recover unsaved maps", "\"%s\" was saved after this copy was made, so the copy is opened as a new map." \
			% entry.original_path.get_file())
	return true


func _show_recovery_dialog(entries: Array[RecoveryStore.Entry]) -> void:
	_controller.end_stroke()
	_recovery_dialog.open_for(entries)


## Returns true if a dialog or menu is open.
func _is_window_open() -> bool:
	return find_children("*", "Window", true, false).any(func(window: Window) -> bool: return window.visible)


func _input(event: InputEvent) -> void:
	# Ends strokes even when the button is released over a panel, which would swallow the event.
	if event.is_action_released(MapCamera.ACTION_PRIMARY):
		_controller.primary_released()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var map_position: Vector2 = _mouse_map_position()
		_controller.update_hover(map_position)
		_controller.primary_dragged(map_position)
		return
	if event.is_action_pressed(MapCamera.ACTION_PRIMARY):
		# Clicking the map takes keyboard focus away from panel fields so shortcuts work.
		get_viewport().gui_release_focus()
		_controller.primary_pressed(_mouse_map_position(), _held_select_mode())
	elif event.is_action_pressed(TerrainPalette.ACTION_SELECTION_CLEAR, false, true):
		_controller.clear_selection()
	elif event.is_action_pressed(ACTION_REDO, false, true):
		_controller.redo()
	elif event.is_action_pressed(ACTION_UNDO, false, true):
		_controller.undo()
	else:
		var tool: int = _tool_for_event(event)
		if tool < 0:
			return
		_controller.active_tool = tool as EditorController.Tool
	get_viewport().set_input_as_handled()


## Returns how a Select-tool click combines with the selection, from the modifiers held.
func _held_select_mode() -> HexSelection.Mode:
	if Input.is_action_pressed(TerrainPalette.ACTION_SELECTION_SUBTRACT):
		return HexSelection.Mode.SUBTRACT
	if Input.is_action_pressed(TerrainPalette.ACTION_SELECTION_ADD):
		return HexSelection.Mode.ADD
	return HexSelection.Mode.REPLACE


## Returns the tool whose shortcut [param event] presses, or -1.
func _tool_for_event(event: InputEvent) -> int:
	for tool: EditorController.Tool in TerrainPalette.TOOL_ACTIONS:
		if event.is_action_pressed(TerrainPalette.TOOL_ACTIONS[tool], false, true):
			return tool
	return -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT and _controller != null:
		_controller.clear_hover()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and _files != null:
		_request_quit()


## Opens the Export PNG options for the current map.
func show_export_dialog() -> void:
	_export_dialog.open_for(_map, _registry, _files.document.display_name().get_basename() + ".png")


## Opens the Generate map dialog for the current map.
func show_generate_dialog() -> void:
	_controller.end_stroke()
	_generate_dialog.open_for(_map, _registry, _biomes)


func _on_generation_apply(command: GenerateCommand) -> void:
	_controller.apply_generation(command)
	if not command.skipped_layers.is_empty():
		_files.show_message("Generate map", "Not changed (locked or missing layers): %s." % ", ".join(command.skipped_layers))


func _on_export_finished(path: String, size: Vector2i, error: String) -> void:
	if error.is_empty():
		_files.show_message("Export PNG", "Exported %d × %d px to \"%s\"." % [size.x, size.y, path])
	else:
		_files.show_message("Could not export PNG", error)


func _exit_tree() -> void:
	get_tree().auto_accept_quit = true


func _request_quit() -> void:
	# The export's progress window is modal and has its own Cancel button.
	if _export_dialog.is_exporting():
		return
	_files.guard(get_tree().quit, "quitting")


func _on_settings_applied(
	p_width: int, p_height: int, p_orientation: HexLayout.HexOrientation, p_hex_size: float
) -> void:
	_files.guard(rebuild_map.bind(p_width, p_height, p_orientation, p_hex_size), "creating a new map")


func _on_map_opened(result: MapSerializer.LoadResult, path: String) -> void:
	open_map(result.map, path, result.editor_state, result.terrain_ids)


func _on_document_changed() -> void:
	var title: String = _files.document.title()
	_top_bar.set_title(title)
	get_window().title = "%s — %s" % [title, MapSerializer.APP_NAME]


## Loads terrain folders not loaded yet. Returns the ones that don't exist.
func _load_terrain_sources(sources: Array[String]) -> Array[String]:
	var missing: Array[String] = []
	var added: int = 0
	for source: String in sources:
		if _loaded_sources.has(source):
			continue
		if not DirAccess.dir_exists_absolute(source):
			missing.append(source)
			continue
		_loaded_sources.append(source)
		added += _registry.load_directory(source)
	if added > 0:
		_refresh_terrains()
	return missing


## Fills an empty registry with the starter terrains and loaded terrain folders (the base
## that sprite packs are applied on).
func _load_base_terrains(registry: TerrainRegistry) -> void:
	for source: String in _loaded_sources:
		registry.load_directory(source)


## Shows the terrain library's current state: palette entries and the map's sprites. If the
## active terrain is gone (its pack was removed), the first terrain becomes active.
func _refresh_terrains() -> void:
	if not _registry.has(_controller.active_terrain) and not _registry.ids().is_empty():
		_controller.active_terrain = _registry.ids()[0]
	_palette.set_terrains(_registry)
	_palette.set_terrain(_controller.active_terrain)
	_terrain_renderer.redraw_all()


## Returns message lines for missing / failed packs and (a few of) their warnings.
func _pack_report_lines(report: SpritePackLibrary.LoadReport) -> Array[String]:
	var lines: Array[String] = []
	if not report.missing.is_empty():
		lines.append("Sprite pack folders not found (their terrains keep their data and show placeholders): %s." \
			% ", ".join(report.missing))
	for failure: String in report.failed:
		lines.append("Sprite pack not loaded: %s" % failure)
	lines.append_array(_limited(report.warnings))
	return lines


func _refresh_pack_dialog() -> void:
	if _pack_dialog.visible:
		_pack_dialog.set_packs(_packs.pack_infos(_map.sprite_packs))


func _report_packs(title: String, report: SpritePackLibrary.LoadReport) -> void:
	_files.show_message(title, "\n".join(_pack_report_lines(report)))


## Returns at most [constant MAX_LISTED_WARNINGS] of [param warnings], plus a count of the rest.
func _limited(warnings: Array[String]) -> Array[String]:
	var lines: Array[String] = []
	lines.assign(warnings.slice(0, MAX_LISTED_WARNINGS))
	if warnings.size() > MAX_LISTED_WARNINGS:
		lines.append("…and %d more warnings." % (warnings.size() - MAX_LISTED_WARNINGS))
	return lines


## Moves the camera to a saved {"position": [x, y], "zoom": z}; fits the map if the value
## is missing or malformed.
func _restore_camera(state: Variant) -> void:
	if state is Dictionary:
		var saved_position: Variant = state.get("position")
		var saved_zoom: Variant = state.get("zoom")
		if saved_position is Array and saved_position.size() == 2 \
				and (saved_position[0] is float or saved_position[0] is int) \
				and (saved_position[1] is float or saved_position[1] is int) \
				and (saved_zoom is float or saved_zoom is int) and saved_zoom > 0.0:
			_camera.position = Vector2(saved_position[0], saved_position[1])
			_camera.zoom_by(saved_zoom / _camera.get_zoom_level())
			_on_view_changed()
			return
	_camera.fit_to_map()


func _mouse_map_position() -> Vector2:
	return _renderer.get_local_mouse_position()


func _on_hovered_changed(hex: Vector2i, inside: bool) -> void:
	_highlight.set_hover(hex, inside)
	_status_bar.set_hover(hex, inside)


func _on_selection_changed() -> void:
	var selection: HexSelection = _controller.selection
	_highlight.set_selection(selection)
	_status_bar.set_selection(selection.size(), selection.first())


func _refresh_layers() -> void:
	_layer_panel.set_layers(_map.get_layers(), _controller.active_layer_id)
	_show_active_layer()


func _on_active_layer_changed(layer_id: int) -> void:
	_layer_panel.set_active_layer(layer_id)
	_show_active_layer()


func _show_active_layer() -> void:
	var layer: MapLayer = _map.get_layer(_controller.active_layer_id)
	if layer == null:
		_status_bar.set_active_layer("", true, false)
	else:
		_status_bar.set_active_layer(layer.name, layer.visible, layer.locked)


## Opens the label editor for the hex the Label tool clicked.
func _on_annotation_requested(layer_id: int, hex: Vector2i, current: MapAnnotation) -> void:
	_annotation_dialog.open_for(layer_id, hex, current, _map.get_layer(layer_id).name)


func _on_terrain_selected(terrain_id: StringName) -> void:
	_controller.active_terrain = terrain_id
	# Picking a terrain means "paint with it", unless a terrain tool is already active.
	if _controller.active_tool != EditorController.Tool.FILL:
		_controller.active_tool = EditorController.Tool.PAINT


func _on_undo_stack_changed() -> void:
	var stack: UndoStack = _controller.undo_stack
	_palette.set_undo_state(stack.can_undo(), stack.can_redo(), stack.undo_description(), stack.redo_description())


func _on_view_changed() -> void:
	var view_rect: Rect2 = _camera.get_view_rect()
	_terrain_renderer.set_view(view_rect, _camera.get_zoom_level())
	_renderer.set_view(view_rect, _camera.get_zoom_level())
	_annotation_renderer.set_view(view_rect, _camera.get_zoom_level())
	_highlight.set_zoom(_camera.get_zoom_level())
	_status_bar.set_zoom(_camera.get_zoom_level())
	# The map moved under a stationary cursor, so the hovered hex may have changed.
	_controller.update_hover(_mouse_map_position())
