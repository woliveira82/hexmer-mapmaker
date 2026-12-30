extends GutTest

const StatusBarScene: PackedScene = preload("res://scenes/editor/status_bar.tscn")


func test_format_helpers() -> void:
	assert_eq(StatusBar.format_hex(Vector2i(0, 1)), "(0, 1)  [col 1, row 1]")
	assert_eq(StatusBar.format_hex(Vector2i(1, 0), HexCoordinates.OffsetType.EVEN_Q), "(1, 0)  [col 1, row 1]")
	assert_eq(StatusBar.format_orientation(HexLayout.HexOrientation.POINTY_TOP), "pointy-top")
	assert_eq(StatusBar.format_orientation(HexLayout.HexOrientation.FLAT_TOP), "flat-top")
	assert_eq(StatusBar.format_zoom(0.254), "25%")
	assert_eq(StatusBar.format_zoom(2.0), "200%")


func test_fields_update() -> void:
	var bar: StatusBar = StatusBarScene.instantiate()
	add_child_autofree(bar)
	bar.set_hover(Vector2i(3, -1), true)
	bar.set_selection(0, Vector2i.ZERO)
	bar.set_map_info(HexGrid.new(100, 80), HexLayout.HexOrientation.FLAT_TOP)
	bar.set_zoom(0.5)
	var texts: PackedStringArray = bar.get_texts()
	assert_string_contains(texts[0], "(3, -1)")
	assert_string_contains(texts[1], StatusBar.NO_HEX_TEXT)
	assert_string_contains(texts[2], "Layer: " + StatusBar.NO_HEX_TEXT)
	assert_string_contains(texts[3], "100 × 80 flat-top")
	assert_string_contains(texts[4], "50%")
	bar.set_hover(Vector2i.ZERO, false)
	assert_string_contains(bar.get_texts()[0], StatusBar.NO_HEX_TEXT)


func test_active_layer_flags() -> void:
	var bar: StatusBar = StatusBarScene.instantiate()
	add_child_autofree(bar)
	bar.set_active_layer("Roads", true, false)
	assert_eq(bar.get_texts()[2], "Layer: Roads")
	bar.set_active_layer("Roads", false, true)
	assert_eq(bar.get_texts()[2], "Layer (hidden, locked): Roads")


func test_selection_text() -> void:
	var bar: StatusBar = StatusBarScene.instantiate()
	add_child_autofree(bar)
	bar.set_selection(1, Vector2i(2, 0))
	assert_string_contains(bar.get_texts()[1], StatusBar.format_hex(Vector2i(2, 0)))
	bar.set_selection(12, Vector2i.ZERO)
	assert_eq(bar.get_texts()[1], "Selected: 12 hexes")


func test_longest_texts_fit_the_smallest_window() -> void:
	# The UI is never laid out narrower than the project's window width (stretch aspect "expand").
	var width: int = ProjectSettings.get_setting("display/window/size/viewport_width")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(width, 648)
	add_child_autofree(viewport)
	var bar: StatusBar = StatusBarScene.instantiate()
	viewport.add_child(bar)
	bar.set_map_info(HexGrid.new(1000, 1000), HexLayout.HexOrientation.POINTY_TOP)
	var hex: Vector2i = HexCoordinates.even_r_to_axial(Vector2i(100, 999))
	bar.set_hover(hex, true)
	bar.set_selection(1, hex)
	bar.set_active_layer("A layer name as long as the layer panel's name field allows it.", false, true)
	bar.set_zoom(8.0)
	await wait_process_frames(2)
	assert_eq(bar.get_global_rect().position.x, 0.0)
	assert_eq(bar.size.x, float(width), "as wide as the window")
	var layer: Label = bar.get_node("%LayerLabel")
	var flags_width: float = layer.get_theme_font("font").get_string_size(
		"Layer (hidden, locked): ", HORIZONTAL_ALIGNMENT_LEFT, -1, layer.get_theme_font_size("font_size")).x
	assert_gt(layer.size.x, flags_width, "the flags are never cut off")
	assert_string_contains(layer.tooltip_text, "allows it.", "the tooltip has the full name")
