class_name GenerationPreview
## Renders layer cell codes into a small preview image: one pixel per hex (column, row in
## even-r offset order), coloured with the top non-empty layer's terrain placeholder colour.
## Pure data in, [Image] out: works headless and is deterministic.

## Colour of empty hexes (no layer has content).
const EMPTY_COLOR: Color = Color(0.0, 0.0, 0.0)
## Colour of terrain IDs missing from the registry (matches the map placeholder).
const MISSING_COLOR: Color = Color(1.0, 0.0, 1.0)


## Returns a [param width] × [param height] RGB image. [param layers] are code arrays (one
## code per grid index, see [method MapCell.encode]) bottom first; later layers cover earlier ones.
static func render(
	width: int, height: int, layers: Array[PackedInt32Array], terrains: TerrainRegistry
) -> Image:
	var count: int = width * height
	var top := PackedInt32Array()
	top.resize(count)
	for codes: PackedInt32Array in layers:
		assert(codes.size() == count, "layer size must match")
		for i: int in count:
			if codes[i] != MapCell.EMPTY:
				top[i] = codes[i]
	var bytes := PackedByteArray()
	bytes.resize(count * 3)
	var colors: Dictionary[int, Color] = {}
	for i: int in count:
		var terrain: int = top[i] >> MapCell.VARIANT_BITS
		if not colors.has(terrain):
			colors[terrain] = _terrain_color(top[i], terrains)
		var color: Color = colors[terrain]
		bytes[i * 3] = color.r8
		bytes[i * 3 + 1] = color.g8
		bytes[i * 3 + 2] = color.b8
	return Image.create_from_data(width, height, false, Image.FORMAT_RGB8, bytes)


static func _terrain_color(code: int, terrains: TerrainRegistry) -> Color:
	if code == MapCell.EMPTY:
		return EMPTY_COLOR
	var definition: TerrainDefinition = terrains.get_definition(MapCell.decode(code).terrain_id)
	return definition.color if definition != null else MISSING_COLOR
