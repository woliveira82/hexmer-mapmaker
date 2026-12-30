class_name EditorController
extends RefCounted
## Editor state shared by tools and UI: the map being edited, hover and selection, the active
## tool, layer and terrain, and the undo history. Works in map-space positions; converting
## from screen space is the view's job.

enum Tool { SELECT, PAINT, ERASE, FILL, ANNOTATE }

## Emitted when the hovered hex changes. [param inside] is false when off the map.
signal hovered_changed(hex: Vector2i, inside: bool)
## Emitted when the selection changes.
signal selection_changed
## Emitted while a selection drag is in progress: the offset rectangle being dragged
## (clipped to the map) and how it will combine with the selection. Emitted once more with
## [param active] false when the drag ends.
signal selection_preview_changed(rect: Rect2i, mode: HexSelection.Mode, active: bool)
## Emitted when the Label tool clicks a hex: the UI should let the user edit the annotation
## at [param hex] on layer [param layer_id] ([param current] is null for a new one) and
## then call [method set_annotation].
signal annotation_requested(layer_id: int, hex: Vector2i, current: MapAnnotation)
## Emitted when the active tool changes.
signal tool_changed(tool: Tool)
## Emitted when the terrain used by the paint tool changes.
signal active_terrain_changed(terrain_id: StringName)
## Emitted when the active layer changes, including when its layer is deleted and a
## neighbour takes over. [param layer_id] is -1 if the map has no layers.
signal active_layer_changed(layer_id: int)

var map: MapData
var registry: TerrainRegistry
## Undo history for edits to [member map]; cleared when the map is replaced.
var undo_stack := UndoStack.new()
## Picks sprite variants when painting.
var rng := RandomNumberGenerator.new()

var grid: HexGrid:
	get:
		return map.grid
var layout: HexLayout:
	get:
		return map.layout

var hovered_hex: Vector2i
var is_hovering: bool = false
## Selected hexes. View state: not part of the undo history; cleared when the map is replaced.
var selection: HexSelection
var has_selection: bool:
	get:
		return not selection.is_empty()

var active_tool: Tool = Tool.SELECT:
	set(value):
		if value == active_tool:
			return
		end_stroke()
		finish_selection_drag()
		active_tool = value
		tool_changed.emit(value)
var active_terrain: StringName:
	set(value):
		if value == active_terrain:
			return
		active_terrain = value
		active_terrain_changed.emit(value)
## Layer that paint and erase act on. Defaults to the bottom layer.
var active_layer_id: int = -1:
	set(value):
		if value == active_layer_id:
			return
		end_stroke()
		active_layer_id = value
		_active_layer_index = map.layer_index(value)
		active_layer_changed.emit(value)

var _stroke: SetCellsCommand
var _stroke_hexes: Dictionary[Vector2i, bool] = {}
var _last_stroke_hex: Vector2i
var _select_dragging: bool = false
var _select_from: Vector2i
var _select_to: Vector2i
var _select_mode: HexSelection.Mode = HexSelection.Mode.REPLACE
## Last known stack index of the active layer, to pick a neighbour if it is deleted.
var _active_layer_index: int = -1


func _init(p_map: MapData, p_registry: TerrainRegistry) -> void:
	map = p_map
	registry = p_registry
	rng.randomize()
	map.layers_changed.connect(_on_layers_changed)
	selection = HexSelection.new(map.grid.width, map.grid.height, map.grid.offset_type)
	_reset_active_layer()
	var ids: Array[StringName] = registry.ids()
	if not ids.is_empty():
		active_terrain = ids[0]


## Switches to a new map. Ends any stroke, clears hover, selection and undo history,
## and makes the bottom layer active.
func set_map(p_map: MapData) -> void:
	end_stroke()
	clear_hover()
	clear_selection()
	map.layers_changed.disconnect(_on_layers_changed)
	map = p_map
	map.layers_changed.connect(_on_layers_changed)
	selection = HexSelection.new(map.grid.width, map.grid.height, map.grid.offset_type)
	undo_stack.clear()
	_reset_active_layer()


# --- Hover and selection --------------------------------------------------------------------

## Updates the hovered hex from a map-space position.
func update_hover(map_position: Vector2) -> void:
	var hex: Vector2i = layout.pixel_to_hex(map_position)
	var inside: bool = grid.contains(hex)
	if inside == is_hovering and (not inside or hex == hovered_hex):
		return
	hovered_hex = hex
	is_hovering = inside
	hovered_changed.emit(hex, inside)


## Clears the hover state, e.g. when the mouse leaves the window.
func clear_hover() -> void:
	if not is_hovering:
		return
	is_hovering = false
	hovered_changed.emit(hovered_hex, false)


## Selects only the hex at a map-space position, or clears the selection if it is off the map.
func select_at(map_position: Vector2) -> void:
	var hex: Vector2i = layout.pixel_to_hex(map_position)
	if grid.contains(hex):
		select(hex)
	else:
		clear_selection()


## Selects only [param hex]. Hexes outside the map are ignored.
func select(hex: Vector2i) -> void:
	if not grid.contains(hex):
		return
	var hexes: Array[Vector2i] = [hex]
	if selection.apply(hexes, HexSelection.Mode.REPLACE):
		selection_changed.emit()


## Combines the hexes of the offset rectangle spanned by [param from_hex] and [param to_hex]
## (clipped to the map) with the selection according to [param mode].
func select_rect(from_hex: Vector2i, to_hex: Vector2i, mode: HexSelection.Mode) -> void:
	if selection.apply_offset_rect(HexSelection.offset_rect_between(from_hex, to_hex, map.grid.offset_type), mode):
		selection_changed.emit()


## Clears the selection, cancelling any selection drag.
func clear_selection() -> void:
	_cancel_selection_drag()
	if selection.clear():
		selection_changed.emit()


## Returns true while a selection rectangle is being dragged.
func is_selecting() -> bool:
	return _select_dragging


## Ends a selection drag, applying its rectangle to the selection.
func finish_selection_drag() -> void:
	if not _select_dragging:
		return
	_cancel_selection_drag()
	select_rect(_select_from, _select_to, _select_mode)


# --- Primary button (tools) -----------------------------------------------------------------

## Handles a primary-button press at a map-space position with the active tool.
## [param select_mode] says how a Select-tool click or drag combines with the selection.
func primary_pressed(map_position: Vector2, select_mode: HexSelection.Mode = HexSelection.Mode.REPLACE) -> void:
	var hex: Vector2i = layout.pixel_to_hex(map_position)
	match active_tool:
		Tool.SELECT:
			finish_selection_drag()
			_select_dragging = true
			_select_from = hex
			_select_to = hex
			_select_mode = select_mode
			_emit_selection_preview()
		Tool.FILL:
			end_stroke()
			fill_at(hex)
		Tool.ANNOTATE:
			end_stroke()
			request_annotation(hex)
		Tool.PAINT, Tool.ERASE:
			end_stroke()
			if not can_edit_active_layer():
				return
			_stroke = SetCellsCommand.new(map, active_layer_id, _stroke_name())
			_last_stroke_hex = hex
			_stroke_hex(hex)


## Continues a stroke to a map-space position. Fills in every hex between the previous
## and current positions so fast drags leave no gaps.
func primary_dragged(map_position: Vector2) -> void:
	var hex: Vector2i = layout.pixel_to_hex(map_position)
	if _select_dragging:
		if hex != _select_to:
			_select_to = hex
			_emit_selection_preview()
		return
	if _stroke == null:
		return
	if hex == _last_stroke_hex:
		return
	var path: Array[Vector2i] = HexCoordinates.line(_last_stroke_hex, hex)
	for i: int in range(1, path.size()):
		_stroke_hex(path[i])
	_last_stroke_hex = hex


## Fills the connected region of matching terrain around [param hex] on the active layer
## with the active terrain, kept inside the selection if there is one. One undo step.
## Returns true if anything changed.
func fill_at(hex: Vector2i) -> bool:
	if not can_edit_active_layer():
		return false
	var command: SetCellsCommand = FillTool.fill(
		map, active_layer_id, hex, active_terrain, _variant_count(), rng, selection
	)
	return undo_stack.execute(command)


## Ends the current stroke (recording it as one undo step) or selection drag.
func primary_released() -> void:
	end_stroke()
	finish_selection_drag()


## Returns true while a paint or erase stroke is in progress.
func is_stroking() -> bool:
	return _stroke != null


## Finishes any stroke in progress, recording it if it changed anything.
func end_stroke() -> void:
	if _stroke == null:
		return
	undo_stack.push_done(_stroke)
	_stroke = null
	_stroke_hexes.clear()


# --- Annotations ----------------------------------------------------------------------------

## Returns the layer whose annotation at [param hex] the Label tool edits: the topmost
## visible, unlocked layer that has one there, else the active layer if it can be edited,
## else -1.
func annotation_layer_at(hex: Vector2i) -> int:
	var layers: Array[MapLayer] = map.get_layers()
	for i: int in range(layers.size() - 1, -1, -1):
		var layer: MapLayer = layers[i]
		if layer.visible and not layer.locked and layer.get_annotation(hex) != null:
			return layer.id
	return active_layer_id if can_edit_active_layer() else -1


## Asks the UI to edit the annotation at [param hex] (see [signal annotation_requested]).
## Returns false, emitting nothing, if the hex is off the map or no layer can take it.
func request_annotation(hex: Vector2i) -> bool:
	if not grid.contains(hex):
		return false
	var layer_id: int = annotation_layer_at(hex)
	if layer_id < 0:
		return false
	annotation_requested.emit(layer_id, hex, map.get_annotation(layer_id, hex))
	return true


## Sets (or with null / an empty annotation removes) the annotation at [param hex] on
## layer [param layer_id], as one undo step. Refused on hidden or locked layers.
## Returns true if anything changed.
func set_annotation(layer_id: int, hex: Vector2i, annotation: MapAnnotation) -> bool:
	var layer: MapLayer = map.get_layer(layer_id)
	if layer == null or not layer.visible or layer.locked:
		return false
	end_stroke()
	return undo_stack.execute(SetAnnotationCommand.new(map, layer_id, hex, annotation))


# --- Layers -------------------------------------------------------------------------------

## Returns true if the active layer exists, is visible and is not locked, i.e. paint and
## erase can act on it.
func can_edit_active_layer() -> bool:
	var layer: MapLayer = map.get_layer(active_layer_id)
	return layer != null and layer.visible and not layer.locked


## Adds an empty layer just above the active one (or on top if none is active), makes it
## active and returns it. An empty [param layer_name] picks a free "Layer N" name. Undoable.
func add_layer(layer_name: String = "") -> MapLayer:
	end_stroke()
	var new_name: String = layer_name.strip_edges()
	if new_name.is_empty():
		new_name = _unique_layer_name()
	var active_index: int = map.layer_index(active_layer_id)
	var command := AddLayerCommand.new(map, new_name, active_index + 1 if active_index >= 0 else -1)
	undo_stack.execute(command)
	active_layer_id = command.layer.id
	return command.layer


## Deletes layer [param layer_id] with its content. The last remaining layer can't be
## deleted. If it was active, the layer below it (or the new bottom) becomes active.
## Undoable. Returns true if deleted.
func delete_layer(layer_id: int) -> bool:
	if map.layer_count() <= 1:
		return false
	end_stroke()
	return undo_stack.execute(RemoveLayerCommand.new(map, layer_id))


## Moves layer [param layer_id] to stack index [param new_index] (0 = bottom, clamped).
## Undoable. Returns true if it moved.
func move_layer(layer_id: int, new_index: int) -> bool:
	end_stroke()
	return undo_stack.execute(MoveLayerCommand.new(map, layer_id, new_index))


## Renames layer [param layer_id]; surrounding spaces are trimmed and blank names refused.
## Undoable. Returns true if the name changed.
func rename_layer(layer_id: int, new_name: String) -> bool:
	var trimmed: String = new_name.strip_edges()
	if trimmed.is_empty():
		return false
	return undo_stack.execute(RenameLayerCommand.new(map, layer_id, trimmed))


## Shows or hides layer [param layer_id]. View state: not recorded in the undo history.
func set_layer_visible(layer_id: int, is_visible: bool) -> bool:
	end_stroke()
	return map.set_layer_visible(layer_id, is_visible)


## Locks or unlocks layer [param layer_id]. View state: not recorded in the undo history.
func set_layer_locked(layer_id: int, is_locked: bool) -> bool:
	end_stroke()
	return map.set_layer_locked(layer_id, is_locked)


# --- Generation -----------------------------------------------------------------------------

## Applies a generated map ([GenerateCommand]) as one undo step (finishing any stroke first).
## Returns false if it changes nothing.
func apply_generation(command: GenerateCommand) -> bool:
	end_stroke()
	return undo_stack.execute(command)


# --- Undo -----------------------------------------------------------------------------------

## Undoes the latest edit (finishing any stroke first). Returns false if nothing to undo.
func undo() -> bool:
	end_stroke()
	return undo_stack.undo()


## Redoes the latest undone edit (finishing any stroke first). Returns false if nothing to redo.
func redo() -> bool:
	end_stroke()
	return undo_stack.redo()


# --- Internals ------------------------------------------------------------------------------

func _emit_selection_preview() -> void:
	var rect: Rect2i = HexSelection.offset_rect_between(_select_from, _select_to, map.grid.offset_type)
	selection_preview_changed.emit(rect.intersection(Rect2i(0, 0, grid.width, grid.height)), _select_mode, true)


func _cancel_selection_drag() -> void:
	if not _select_dragging:
		return
	_select_dragging = false
	selection_preview_changed.emit(Rect2i(), _select_mode, false)


func _stroke_hex(hex: Vector2i) -> void:
	if _stroke_hexes.has(hex):
		return
	_stroke_hexes[hex] = true
	var hexes: Array[Vector2i] = [hex]
	var segment: SetCellsCommand
	if active_tool == Tool.ERASE:
		segment = SetCellsCommand.erase(map, active_layer_id, hexes)
	else:
		var current: MapCell = map.get_cell(active_layer_id, hex)
		if active_terrain.is_empty() or (current != null and current.terrain_id == active_terrain):
			return  # Same terrain: keep its existing variant.
		segment = SetCellsCommand.paint(map, active_layer_id, hexes, MapCell.new(active_terrain, _pick_variant()))
	if segment.is_empty():
		return
	segment.do()
	_stroke.merge(segment)


func _pick_variant() -> int:
	var count: int = _variant_count()
	return rng.randi_range(0, count - 1) if count > 1 else 0


func _variant_count() -> int:
	var definition: TerrainDefinition = registry.get_definition(active_terrain)
	return definition.variants.size() if definition != null else 0


func _stroke_name() -> String:
	return "Erase" if active_tool == Tool.ERASE else "Paint"


func _reset_active_layer() -> void:
	var layers: Array[MapLayer] = map.get_layers()
	active_layer_id = layers[0].id if not layers.is_empty() else -1
	_active_layer_index = map.layer_index(active_layer_id)


## Keeps the active layer valid when layers are removed (by a command or its undo/redo).
func _on_layers_changed() -> void:
	var index: int = map.layer_index(active_layer_id)
	if index >= 0:
		_active_layer_index = index
		return
	var layers: Array[MapLayer] = map.get_layers()
	if layers.is_empty():
		active_layer_id = -1
		return
	active_layer_id = layers[clampi(_active_layer_index - 1, 0, layers.size() - 1)].id


func _unique_layer_name() -> String:
	var names: Dictionary[String, bool] = {}
	for layer: MapLayer in map.get_layers():
		names[layer.name] = true
	var number: int = map.layer_count() + 1
	while names.has("Layer %d" % number):
		number += 1
	return "Layer %d" % number
