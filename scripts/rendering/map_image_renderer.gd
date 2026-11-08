class_name MapImageRenderer
extends RefCounted
## Renders a [MapData] into an [Image] on the CPU, for PNG export. Independent of the
## viewport and window size, works headless, and gives the same pixels for the same map
## and settings. Each sprite variant / placeholder colour is scaled and clipped to the hex
## shape once; every hex is then one native [method Image.blend_rect] call.
##
## Sprites are mapped like the on-screen renderer: the square texture spans the hex's
## 2·size bounding square and is clipped to the hexagon.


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

var _box_size: Vector2i
var _box_center: Vector2
var _fill_mask: PackedByteArray
var _grid_mask: PackedByteArray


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
	last_error = ""
	var size: Vector2i = output_size(map, settings)
	if not is_size_allowed(size):
		last_error = "The image would be %d × %d px; the limit is %d px per side and %d megapixels. Lower the scale." % [
			size.x, size.y, MAX_SIDE, MAX_PIXELS / 1_000_000]
		return null
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(settings.background)
	_build_masks(map.layout, settings.scale)

	var origin: Vector2 = Vector2.ONE * settings.margin - map_bounds(map).position * settings.scale
	var stamps: Dictionary[int, Image] = {}  # cell code -> clipped hex image
	for layer: MapLayer in map.get_layers():
		if not layer.visible or layer.cell_count() == 0:
			continue
		var codes: PackedInt32Array = layer.get_codes()
		_each_hex(map, settings.scale, origin, func(index: int, dst: Vector2i) -> void:
			var code: int = codes[index]
			if code == MapCell.EMPTY:
				return
			var stamp: Image = stamps.get(code)
			if stamp == null:
				stamp = _make_stamp(MapCell.decode(code), registry)
				stamps[code] = stamp
			image.blend_rect(stamp, Rect2i(Vector2i.ZERO, _box_size), dst))
	if settings.show_grid:
		var grid_stamp: Image = _solid_stamp(settings.grid_color, _grid_mask)
		_each_hex(map, settings.scale, origin, func(_index: int, dst: Vector2i) -> void:
			image.blend_rect(grid_stamp, Rect2i(Vector2i.ZERO, _box_size), dst))
	return image


## Renders and writes a PNG to [param path]. Returns "" or an error message.
func export_png(map: MapData, registry: TerrainRegistry, settings: Settings, path: String) -> String:
	if not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return "Could not write \"%s\": the folder does not exist." % path
	var image: Image = render(map, registry, settings)
	if image == null:
		return last_error
	var error: Error = image.save_png(path)
	if error != OK:
		return "Could not write \"%s\": %s" % [path, error_string(error)]
	return ""


## Calls [param visit] with (grid index, top-left output pixel of the hex box) for every hex.
## Even-r centres are linear along a row, so each row needs one conversion.
func _each_hex(map: MapData, scale: float, origin: Vector2, visit: Callable) -> void:
	var layout: HexLayout = map.layout
	var width: int = map.grid.width
	var step: Vector2 = (layout.hex_to_pixel(Vector2i(1, 0)) - layout.hex_to_pixel(Vector2i.ZERO)) * scale
	var index: int = 0
	for row: int in map.grid.height:
		var center: Vector2 = origin + layout.hex_to_pixel(HexCoordinates.even_r_to_axial(Vector2i(0, row))) * scale
		var corner: Vector2 = center - _box_center
		for col: int in width:
			visit.call(index, Vector2i(roundi(corner.x), roundi(corner.y)))
			corner += step
			index += 1


## Builds the hex fill mask and the grid line mask (one byte per pixel of the hex box).
func _build_masks(layout: HexLayout, scale: float) -> void:
	var half: Vector2 = layout.hex_size * scale
	_box_size = Vector2i(ceili(half.x * 2.0 + SEAM_OVERLAP * 2.0) + 1, ceili(half.y * 2.0 + SEAM_OVERLAP * 2.0) + 1)
	_box_center = Vector2(_box_size) / 2.0
	var hexagon := PackedVector2Array()
	for i: int in 6:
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


## Returns the hex-clipped image for [param cell]: its sprite variant, else the terrain's
## placeholder colour, else [member missing_color].
func _make_stamp(cell: MapCell, registry: TerrainRegistry) -> Image:
	var definition: TerrainDefinition = registry.get_definition(cell.terrain_id)
	if definition == null:
		return _solid_stamp(missing_color, _fill_mask)
	var texture: Texture2D = definition.get_variant_texture(cell.variant)
	var sprite: Image = texture.get_image() if texture != null else null
	if sprite == null or sprite.is_empty():
		return _solid_stamp(definition.color, _fill_mask)
	sprite = sprite.duplicate()
	if sprite.is_compressed():
		sprite.decompress()
	sprite.convert(Image.FORMAT_RGBA8)
	sprite.resize(_box_size.x, _box_size.y, Image.INTERPOLATE_LANCZOS)
	_apply_mask(sprite, _fill_mask)
	return sprite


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
