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
	return render_with_colors(width, height, layers, terrain_colors(terrains))


## Returns the preview colour of every known terrain, by terrain index
## ([code]code >> MapCell.VARIANT_BITS[/code]). Main thread only (reads [MapCell]'s tables).
static func terrain_colors(terrains: TerrainRegistry) -> PackedColorArray:
	var colors := PackedColorArray([EMPTY_COLOR])
	for index: int in range(1, MapCell.terrain_index_count()):
		var definition: TerrainDefinition = terrains.get_definition(MapCell.terrain_id_at(index))
		colors.append(definition.color if definition != null else MISSING_COLOR)
	return colors


## [method render] with [param colors] from [method terrain_colors]. Safe on any thread.
static func render_with_colors(
	width: int, height: int, layers: Array[PackedInt32Array], colors: PackedColorArray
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
	for i: int in count:
		var color: Color = colors[top[i] >> MapCell.VARIANT_BITS]
		bytes[i * 3] = color.r8
		bytes[i * 3 + 1] = color.g8
		bytes[i * 3 + 2] = color.b8
	return Image.create_from_data(width, height, false, Image.FORMAT_RGB8, bytes)
