class_name StatusBar
extends PanelContainer
## Bottom status bar: hovered and selected hex, active layer, map dimensions/orientation and zoom.
## The layer field takes the room the others leave and is shortened with "…" if needed, so
## the bar never gets wider than the window.

const NO_HEX_TEXT: String = "—"

var _offset_type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R

@onready var _hover_label: Label = %HoverLabel
@onready var _selected_label: Label = %SelectedLabel
@onready var _layer_label: Label = %LayerLabel
@onready var _map_label: Label = %MapLabel
@onready var _zoom_label: Label = %ZoomLabel


## Formats a hex as axial coordinates plus its offset of [param type].
static func format_hex(
		hex: Vector2i, type: HexCoordinates.OffsetType = HexCoordinates.OffsetType.EVEN_R) -> String:
	var offset: Vector2i = HexCoordinates.axial_to_offset(hex, type)
	return "(%d, %d)  [col %d, row %d]" % [hex.x, hex.y, offset.x, offset.y]


## Formats an orientation as e.g. "pointy-top".
static func format_orientation(orientation: HexLayout.HexOrientation) -> String:
	return String(HexLayout.HexOrientation.keys()[orientation]).to_lower().replace("_", "-")


## Formats a zoom level as a whole percentage, e.g. 0.25 → "25%".
static func format_zoom(zoom_level: float) -> String:
	return "%d%%" % roundi(zoom_level * 100.0)


## Shows the hovered hex, or a dash when the cursor is off the map.
func set_hover(hex: Vector2i, inside: bool) -> void:
	_hover_label.text = "Hex: %s" % (format_hex(hex, _offset_type) if inside else NO_HEX_TEXT)


## Shows the selection: a dash when empty, the hex when [param count] is 1 (pass it as
## [param hex]), otherwise the number of hexes.
func set_selection(count: int, hex: Vector2i) -> void:
	var text: String = NO_HEX_TEXT
	if count == 1:
		text = format_hex(hex, _offset_type)
	elif count > 1:
		text = "%d hexes" % count
	_selected_label.text = "Selected: %s" % text


## Shows the active layer's name, flagged if it is hidden or locked (paint and erase
## don't act on it then). The flags come first so that shortening never hides them. An
## empty [param layer_name] shows a dash.
func set_active_layer(layer_name: String, is_visible: bool, is_locked: bool) -> void:
	var flags: Array[String] = []
	if not is_visible:
		flags.append("hidden")
	if is_locked:
		flags.append("locked")
	var flag_text: String = " (%s)" % ", ".join(flags) if not flags.is_empty() else ""
	_layer_label.text = "Layer%s: %s" % [flag_text, layer_name if not layer_name.is_empty() else NO_HEX_TEXT]
	_layer_label.tooltip_text = _layer_label.text


## Shows the map dimensions and orientation, and uses the grid's columns and rows for hexes
## shown from now on.
func set_map_info(grid: HexGrid, orientation: HexLayout.HexOrientation) -> void:
	_offset_type = grid.offset_type
	_map_label.text = "Map: %d × %d %s" % [grid.width, grid.height, format_orientation(orientation)]


## Shows the zoom percentage.
func set_zoom(zoom_level: float) -> void:
	_zoom_label.text = "Zoom: %s" % format_zoom(zoom_level)


## Returns the text currently shown in each field, in display order.
func get_texts() -> PackedStringArray:
	return PackedStringArray([_hover_label.text, _selected_label.text, _layer_label.text, _map_label.text, _zoom_label.text])
