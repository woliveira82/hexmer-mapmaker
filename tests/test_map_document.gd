extends GutTest
## MapDocument: path, unsaved-changes tracking and title.

var _map: MapData
var _doc: MapDocument


func before_each() -> void:
	_map = MapData.create_default(HexGrid.new(4, 4), HexLayout.new())
	_doc = MapDocument.new()
	_doc.attach(_map)


func test_new_document_is_clean_and_untitled() -> void:
	assert_false(_doc.is_dirty)
	assert_false(_doc.has_path())
	assert_eq(_doc.title(), MapDocument.UNTITLED)


func test_every_kind_of_map_change_marks_dirty() -> void:
	var layer_id: int = _map.get_layers()[0].id
	var edits: Array[Callable] = [
		func() -> void: _map.set_cell(layer_id, Vector2i.ZERO, MapCell.new(&"water")),
		func() -> void: _map.fill_layer(layer_id, MapCell.new(&"forest")),
		func() -> void: _map.set_layer_visible(layer_id, false),
		func() -> void: _map.rename_layer(layer_id, "Ground"),
		func() -> void: _map.add_layer("New"),
	]
	for edit: Callable in edits:
		_doc.mark_saved("user://a.hexmer")
		edit.call()
		assert_true(_doc.is_dirty)


func test_save_marks_clean_and_names_the_file() -> void:
	watch_signals(_doc)
	_map.set_cell(_map.get_layers()[0].id, Vector2i.ZERO, MapCell.new(&"water"))
	assert_eq(_doc.title(), "Untitled*")
	_map.set_cell(_map.get_layers()[0].id, Vector2i(1, 0), MapCell.new(&"water"))
	assert_signal_emit_count(_doc, "changed", 1, "only the first change emits")
	_doc.mark_saved("C:/maps/world.hexmer")
	assert_false(_doc.is_dirty)
	assert_eq(_doc.path, "C:/maps/world.hexmer")
	assert_eq(_doc.title(), "world.hexmer")


func test_reattaching_stops_tracking_the_old_map() -> void:
	var other := MapData.create_default(HexGrid.new(2, 2), HexLayout.new())
	_doc.attach(other, "user://other.hexmer")
	assert_eq(_doc.map, other)
	assert_eq(_doc.display_name(), "other.hexmer")
	_map.set_cell(_map.get_layers()[0].id, Vector2i.ZERO, MapCell.new(&"water"))
	assert_false(_doc.is_dirty, "edits to the previous map are ignored")
