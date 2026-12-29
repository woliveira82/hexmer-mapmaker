class_name MapImageRenderer
extends RefCounted
## Renders a [MapData] into an [Image] on the CPU, for PNG export. Independent of the
## viewport and window size, works headless, and gives the same pixels for the same map
## and settings. Each sprite variant / placeholder colour is scaled and clipped to the hex
## shape once; every hex is then one native [method Image.blend_rect] call.
##
## Sprites are mapped like the on-screen renderer: a TERRAIN texture spans the hex's
## 2·size bounding square and is clipped to the hexagon; OBJECT sprites are drawn whole
## (scaled and offset) after all terrain; then the grid, then annotations ([AnnotationPainter]). Per-hex rotation / mirroring follows
## [method TerrainDefinition.placement_index]; each (cell, placement) stamp is built once.
##
## Work is split so it can run off the main thread: [method prepare] (main thread, fast)
## copies everything that touches the map, textures or fonts; [method render_prepared] and
## [method write_png] use only that copy and may run on a [Thread]. Meanwhile
## [method progress], [method is_writing] and [method cancel] are safe from any thread.
## [method render] and [method export_png] do both steps in one blocking call.


## Export options.
class Settings:
	extends RefCounted
	## Output pixels per map unit (1.0 = the hex size in pixels as set in the map).
	var scale: float = 1.0
	## Draw the hex grid on top.
	var show_grid: bool = false
	var grid_color: Color = Color(0.42, 0.46, 0.52)
	## Background colour; alpha 0 gives a transparent PNG.
	var background: Color = Color(0.11, 0.12, 0.14)
	## Empty border around the map, in output pixels.
	var margin: int = 0
	## Draw labels and markers on top.
	var show_annotations: bool = true


## Largest output width or height.
const MAX_SIDE: int = 16384
## Largest output width × height (RGBA8: 512 MB).
const MAX_PIXELS: int = 1 << 27
## Hex edges are grown by this many pixels so neighbours overlap instead of leaving seams
## (positions are rounded to whole pixels).
const SEAM_OVERLAP: float = 0.5

## Placeholder colour for terrain IDs the registry doesn't know (as on screen).
var missing_color: Color = Color(1.0, 0.0, 1.0)
## Why the last [method render] returned null; empty otherwise.
var last_error: String = ""

var _settings: Settings
var _layout: HexLayout
var _grid_size: Vector2i
var _size: Vector2i
var _origin: Vector2
var _layers: Array[LayerSnapshot] = []
var _sources: Dictionary[int, CellSource] = {}
var _annotations: AnnotationPainter

## Guards the members below, which are shared between threads.
var _mutex := Mutex.new()
var _cancelled: bool = false
var _committed: bool = false
var _writing: bool = false
var _rows_done: int = 0
var _rows_total: int = 1

var _box_size: Vector2i
var _box_center: Vector2
var _fill_mask: PackedByteArray
var _grid_mask: PackedByteArray
var _scale: float = 1.0
var _hex_size: Vector2
var _corner_offsets: PackedVector2Array


## A prepared image and where its top-left goes relative to the hex box's top-left.
class Stamp:
	extends RefCounted
	var image: Image
	var offset: Vector2i = Vector2i.ZERO


## A visible layer's cell codes, and which passes it has anything to draw in.
class LayerSnapshot:
	extends RefCounted
	var codes: PackedInt32Array
	var has_terrain: bool = false
	var has_objects: bool = false


## What a cell code draws: its definition (null if unknown) and RGBA8 sprite (null if none).
class CellSource:
	extends RefCounted
	var definition: TerrainDefinition
	var sprite: Image

	func is_object() -> bool:
		return definition != null and definition.is_object()


## Returns the map-space rectangle covered by the map's hexes.
static func map_bounds(map: MapData) -> Rect2:
	return map.layout.offset_rect_bounds(Rect2i(0, 0, map.grid.width, map.grid.height))


## Returns the output image size for [param settings].
static func output_size(map: MapData, settings: Settings) -> Vector2i:
	var size: Vector2 = map_bounds(map).size * settings.scale
	return Vector2i(maxi(1, ceili(size.x)), maxi(1, ceili(size.y))) + Vector2i.ONE * settings.margin * 2


## Returns true if [param size] is within [constant MAX_SIDE] and [constant MAX_PIXELS].
static func is_size_allowed(size: Vector2i) -> bool:
	return size.x <= MAX_SIDE and size.y <= MAX_SIDE and size.x * size.y <= MAX_PIXELS


## Returns the largest scale whose output (with [param margin]) is within the limits.
static func max_scale(map: MapData, margin: int = 0) -> float:
	var bounds: Vector2 = map_bounds(map).size
	var room: float = float(MAX_SIDE - margin * 2)
	var by_side: float = minf(room / bounds.x, room / bounds.y)
	var by_pixels: float = sqrt(float(MAX_PIXELS) / (bounds.x * bounds.y))
	# Shave a little off so rounding up never crosses a limit.
	return minf(by_side, by_pixels) * 0.999


## Renders [param map]'s visible layers (bottom first), resolving terrains through
## [param registry]. Returns null and sets [member last_error] if the image would be too large.
func render(map: MapData, registry: TerrainRegistry, settings: Settings) -> Image:
	return render_prepared() if prepare(map, registry, settings) else null


## Renders and writes a PNG to [param path]. Returns "" or an error message.
func export_png(map: MapData, registry: TerrainRegistry, settings: Settings, path: String) -> String:
	return write_png(path) if prepare(map, registry, settings) else last_error


## Copies what the export needs from [param map] and [param registry]; later changes to them
## don't affect it. Main thread only (reads textures and fonts). Use one renderer per export
## when cancelling. Returns false and sets [member last_error] if the image would be too large.
func prepare(map: MapData, registry: TerrainRegistry, settings: Settings) -> bool:
	last_error = ""
	_size = output_size(map, settings)
	if not is_size_allowed(_size):
		last_error = "The image would be %d × %d px; the limit is %d px per side and %d megapixels. Lower the scale." % [
			_size.x, _size.y, MAX_SIDE, MAX_PIXELS / 1_000_000]
		return false
	_settings = settings
	_layout = HexLayout.new(map.layout.orientation, map.layout.hex_size, map.layout.origin)
	_grid_size = Vector2i(map.grid.width, map.grid.height)
	_origin = Vector2.ONE * settings.margin - map_bounds(map).position * settings.scale
	_layers.clear()
	_sources.clear()
	var passes: int = 1 if settings.show_grid else 0
	for layer: MapLayer in map.get_layers():
		if not layer.visible or layer.cell_count() == 0:
			continue
		var snapshot: LayerSnapshot = _snapshot_layer(layer, registry)
		_layers.append(snapshot)
		passes += int(snapshot.has_terrain) + int(snapshot.has_objects)
	_annotations = null
	if settings.show_annotations:
		_annotations = AnnotationPainter.new()
		_annotations.prepare(map, settings.scale, _origin)
	_rows_done = 0
	_rows_total = maxi(passes * _grid_size.y, 1)
	return true


## Renders what [method prepare] copied. Returns null if cancelled. Any thread.
func render_prepared() -> Image:
	var image := Image.create_empty(_size.x, _size.y, false, Image.FORMAT_RGBA8)
	image.fill(_settings.background)
	_build_masks(_layout, _settings.scale)
	# (code, placement) key -> stamp.
	var stamps: Dictionary[int, Stamp] = {}
	for object_pass: bool in [false, true]:
		for layer: LayerSnapshot in _layers:
			if not (layer.has_objects if object_pass else layer.has_terrain):
				continue
			if not _blend_layer(image, layer.codes, object_pass, stamps):
				return null
	if _settings.show_grid:
		var grid_stamp: Image = _solid_stamp(_settings.grid_color, _grid_mask)
		var drawn: bool = _each_hex(func(_index: int, dst: Vector2i, _hex: Vector2i) -> void:
			image.blend_rect(grid_stamp, Rect2i(Vector2i.ZERO, _box_size), dst))
		if not drawn:
			return null
	if _annotations != null and not _annotations.blend(image, is_cancelled):
		return null
	return image


## Renders what [method prepare] copied and writes it to [param path], through a temporary
## file so that a failed or cancelled export leaves an existing file untouched. Any thread.
## Returns "" or an error message; also "" if cancelled (see [method is_cancelled]).
func write_png(path: String) -> String:
	if not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return "Could not write \"%s\": the folder does not exist." % path
	var image: Image = render_prepared()
	if image == null:
		return ""
	_set_writing(true)
	var temp_path: String = path + ".tmp"
	var error: Error = image.save_png(temp_path)
	if error == OK and _commit():
		error = DirAccess.rename_absolute(temp_path, path)
		if error == OK:
			return ""
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)
	if error != OK:
		return "Could not write \"%s\": %s" % [path, error_string(error)]
	return ""


## Asks a running export to stop soon. No effect once the finished file is being put in place.
func cancel() -> void:
	_mutex.lock()
	_cancelled = not _committed
	_mutex.unlock()


## Returns true if [method cancel] stopped (or will stop) the export.
func is_cancelled() -> bool:
	_mutex.lock()
	var result: bool = _cancelled
	_mutex.unlock()
	return result


## Returns how much has been rendered (0–1). Writing the PNG file comes after 1.
func progress() -> float:
	_mutex.lock()
	var result: float = float(_rows_done) / _rows_total
	_mutex.unlock()
	return result


## Returns true once rendering is done and the PNG file is being written.
func is_writing() -> bool:
	_mutex.lock()
	var result: bool = _writing
	_mutex.unlock()
	return result


func _set_writing(value: bool) -> void:
	_mutex.lock()
	_writing = value
	_mutex.unlock()


## Decides between cancelling and finishing: returns false if cancelled, else rules out a
## later [method cancel].
func _commit() -> bool:
	_mutex.lock()
	_committed = not _cancelled
	var result: bool = _committed
	_mutex.unlock()
	return result


## Counts one finished row. Returns false if the export was cancelled.
func _advance() -> bool:
	_mutex.lock()
	_rows_done += 1
	var result: bool = not _cancelled
	_mutex.unlock()
	return result


## Copies [param layer]'s codes and adds the sources of the codes it uses.
func _snapshot_layer(layer: MapLayer, registry: TerrainRegistry) -> LayerSnapshot:
	var snapshot := LayerSnapshot.new()
	snapshot.codes = layer.get_codes()
	# Distinct codes by hopping through a sorted copy: native, unlike a loop over every hex.
	var sorted: PackedInt32Array = snapshot.codes.duplicate()
	sorted.sort()
	var i: int = 0
	while i < sorted.size():
		var code: int = sorted[i]
		i = sorted.bsearch(code + 1)
		if code == MapCell.EMPTY:
			continue
		if not _sources.has(code):
			var cell: MapCell = MapCell.decode(code)
			var source := CellSource.new()
			source.definition = registry.get_definition(cell.terrain_id)
			if source.definition != null:
				source.sprite = _sprite_image(source.definition, cell.variant)
			_sources[code] = source
		if _sources[code].is_object():
			snapshot.has_objects = true
		else:
			snapshot.has_terrain = true
	return snapshot


## Blends one layer's terrain or object cells. Returns false if cancelled.
func _blend_layer(image: Image, codes: PackedInt32Array, object_pass: bool, stamps: Dictionary[int, Stamp]) -> bool:
	return _each_hex(func(index: int, dst: Vector2i, offset_hex: Vector2i) -> void:
		var code: int = codes[index]
		if code == MapCell.EMPTY:
			return
		var source: CellSource = _sources[code]
		if source.is_object() != object_pass:
			return
		var definition: TerrainDefinition = source.definition
		var placement: int = 0
		if definition != null and (definition.random_flip or definition.random_rotation):
			placement = definition.placement_index(HexCoordinates.even_r_to_axial(offset_hex))
		var key: int = code * 16 + placement
		var stamp: Stamp = stamps.get(key)
		if stamp == null:
			stamp = _make_stamp(source, placement)
			stamps[key] = stamp
		image.blend_rect(stamp.image, Rect2i(Vector2i.ZERO, stamp.image.get_size()), dst + stamp.offset))


## Calls [param visit] with (grid index, top-left output pixel of the hex box, even-r offset
## coordinates) for every hex. Returns false if cancelled (checked after each row).
## Even-r centres are linear along a row, so each row needs one conversion.
func _each_hex(visit: Callable) -> bool:
	var scale: float = _settings.scale
	var step: Vector2 = (_layout.hex_to_pixel(Vector2i(1, 0)) - _layout.hex_to_pixel(Vector2i.ZERO)) * scale
	var index: int = 0
	for row: int in _grid_size.y:
		var center: Vector2 = _origin + _layout.hex_to_pixel(HexCoordinates.even_r_to_axial(Vector2i(0, row))) * scale
		var corner: Vector2 = center - _box_center
		for col: int in _grid_size.x:
			visit.call(index, Vector2i(roundi(corner.x), roundi(corner.y)), Vector2i(col, row))
			corner += step
			index += 1
		if not _advance():
			return false
	return true


## Builds the hex fill mask and the grid line mask (one byte per pixel of the hex box).
func _build_masks(layout: HexLayout, scale: float) -> void:
	var half: Vector2 = layout.hex_size * scale
	_scale = scale
	_hex_size = layout.hex_size
	_box_size = Vector2i(ceili(half.x * 2.0 + SEAM_OVERLAP * 2.0) + 1, ceili(half.y * 2.0 + SEAM_OVERLAP * 2.0) + 1)
	_box_center = Vector2(_box_size) / 2.0
	var hexagon := PackedVector2Array()
	_corner_offsets = PackedVector2Array()
	for i: int in 6:
		_corner_offsets.append(layout.corner_offset(i))
		hexagon.append(_box_center + layout.corner_offset(i) * scale)
	var grown: PackedVector2Array = _offset(hexagon, SEAM_OVERLAP)
	var shrunk: PackedVector2Array = _offset(hexagon, -SEAM_OVERLAP)
	_fill_mask = PackedByteArray()
	_fill_mask.resize(_box_size.x * _box_size.y)
	_grid_mask = _fill_mask.duplicate()
	var i: int = 0
	for y: int in _box_size.y:
		for x: int in _box_size.x:
			var point := Vector2(x + 0.5, y + 0.5)
			if Geometry2D.is_point_in_polygon(point, grown):
				_fill_mask[i] = 1
				if shrunk.is_empty() or not Geometry2D.is_point_in_polygon(point, shrunk):
					_grid_mask[i] = 1
			i += 1


## Returns [param polygon] grown (positive) or shrunk (negative) by [param delta] pixels;
## empty if it shrinks away.
static func _offset(polygon: PackedVector2Array, delta: float) -> PackedVector2Array:
	var result: Array[PackedVector2Array] = Geometry2D.offset_polygon(polygon, delta, Geometry2D.JOIN_MITER)
	return result[0] if not result.is_empty() else PackedVector2Array()


## Returns the stamp for [param source] with placement [param placement]: TERRAIN cells give
## the hex-clipped sprite variant (else the placeholder colour, else [member missing_color]);
## OBJECT cells give the whole sprite, scaled, offset and transformed (else a small hexagon
## in the placeholder colour).
func _make_stamp(source: CellSource, placement: int) -> Stamp:
	var definition: TerrainDefinition = source.definition
	var stamp := Stamp.new()
	if definition == null:
		stamp.image = _solid_stamp(missing_color, _fill_mask)
		return stamp
	# A copy: stamps resize it, and each placement needs the original.
	var sprite: Image = source.sprite.duplicate() if source.sprite != null else null
	if definition.is_object():
		return _make_object_stamp(definition, sprite, placement)
	if sprite == null:
		stamp.image = _solid_stamp(definition.color, _fill_mask)
		return stamp
	if placement == 0:
		sprite.resize(_box_size.x, _box_size.y, Image.INTERPOLATE_LANCZOS)
	else:
		# The texture spans the 2·size square around the hex centre, in output pixels.
		var span: Vector2 = _hex_size * 2.0 * _scale
		sprite.resize(maxi(roundi(span.x), 1), maxi(roundi(span.y), 1), Image.INTERPOLATE_LANCZOS)
		sprite = _transformed(sprite, _box_size, _box_center, placement)
	_apply_mask(sprite, _fill_mask)
	stamp.image = sprite
	return stamp


func _make_object_stamp(definition: TerrainDefinition, sprite: Image, placement: int) -> Stamp:
	var stamp := Stamp.new()
	var anchor: Vector2 = _box_center + definition.sprite_offset * _hex_size * _scale
	if sprite == null:
		var size: Vector2i = _box_size
		var hexagon := PackedVector2Array()
		var center: Vector2 = Vector2(size) / 2.0
		for offset: Vector2 in _corner_offsets:
			hexagon.append(center + offset * _scale * TerrainDefinition.OBJECT_PLACEHOLDER_SCALE)
		stamp.image = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
		for y: int in size.y:
			for x: int in size.x:
				if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), hexagon):
					stamp.image.set_pixel(x, y, definition.color)
		stamp.offset = Vector2i((anchor - center).round())
		return stamp
	var span: Vector2 = _hex_size * 2.0 * _scale * definition.sprite_scale
	sprite.resize(maxi(roundi(span.x), 1), maxi(roundi(span.y), 1), Image.INTERPOLATE_LANCZOS)
	if placement != 0:
		var to_map: Transform2D = TerrainDefinition.placement_transform(placement)
		var bounds := Rect2(to_map * (-span / 2.0), Vector2.ZERO)
		for corner: Vector2 in [Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			bounds = bounds.expand(to_map * (corner * span / 2.0))
		var size := Vector2i(ceili(bounds.size.x) + 1, ceili(bounds.size.y) + 1)
		sprite = _transformed(sprite, size, Vector2(size) / 2.0, placement)
	stamp.image = sprite
	stamp.offset = Vector2i((anchor - Vector2(sprite.get_size()) / 2.0).round())
	return stamp


## Returns an RGBA8 copy of the definition's sprite for [param variant], or null. Main thread
## only: may read the texture back from the GPU.
func _sprite_image(definition: TerrainDefinition, variant: int) -> Image:
	var texture: Texture2D = definition.get_variant_texture(variant)
	var sprite: Image = texture.get_image() if texture != null else null
	if sprite == null or sprite.is_empty():
		return null
	sprite = sprite.duplicate()
	if sprite.is_compressed():
		sprite.decompress()
	sprite.convert(Image.FORMAT_RGBA8)
	return sprite


## Returns an image of [param size] whose pixels show [param source] centred at
## [param center], rotated/mirrored by [param placement] (bilinear sampling; transparent
## outside the source).
func _transformed(source: Image, size: Vector2i, center: Vector2, placement: int) -> Image:
	var to_source: Transform2D = TerrainDefinition.placement_transform(placement).affine_inverse()
	var source_center: Vector2 = Vector2(source.get_size()) / 2.0
	var result := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var last := Vector2(source.get_width() - 1, source.get_height() - 1)
	for y: int in size.y:
		for x: int in size.x:
			var p: Vector2 = to_source * (Vector2(x + 0.5, y + 0.5) - center) + source_center - Vector2(0.5, 0.5)
			if p.x < -0.5 or p.y < -0.5 or p.x > last.x + 0.5 or p.y > last.y + 0.5:
				continue
			p = p.clamp(Vector2.ZERO, last)
			var p0 := Vector2i(floori(p.x), floori(p.y))
			var p1 := Vector2i(mini(p0.x + 1, int(last.x)), mini(p0.y + 1, int(last.y)))
			var f: Vector2 = p - Vector2(p0)
			var top: Color = source.get_pixel(p0.x, p0.y).lerp(source.get_pixel(p1.x, p0.y), f.x)
			var bottom: Color = source.get_pixel(p0.x, p1.y).lerp(source.get_pixel(p1.x, p1.y), f.x)
			result.set_pixel(x, y, top.lerp(bottom, f.y))
	return result


func _solid_stamp(color: Color, mask: PackedByteArray) -> Image:
	var stamp := Image.create_empty(_box_size.x, _box_size.y, false, Image.FORMAT_RGBA8)
	stamp.fill(color)
	_apply_mask(stamp, mask)
	return stamp


## Clears the alpha of every pixel outside [param mask] (RGBA8 data: alpha is every 4th byte).
func _apply_mask(image: Image, mask: PackedByteArray) -> void:
	var data: PackedByteArray = image.get_data()
	for i: int in mask.size():
		if mask[i] == 0:
			data[i * 4 + 3] = 0
	image.set_data(_box_size.x, _box_size.y, false, Image.FORMAT_RGBA8, data)
