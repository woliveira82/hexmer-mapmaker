class_name MapGenerator
## Procedural terrain for a hex grid, in separate passes: elevation → land/water →
## temperature and moisture → biomes → mountains and hills → rivers and lakes → forests →
## sprite variants. No UI or scene dependencies. Deterministic: every random choice and
## noise field comes from one [RandomNumberGenerator] seeded with
## [member GenerationSettings.map_seed], so the same grid size and settings always give the
## same [GenerationResult].
##
## Noise is sampled in "map-width units" (x from 0 to 1 across the map), so continents keep
## their shape when the map size changes; small-scale detail (terrain patches, forests) is
## sampled per hex instead.
##
## [method generate] does it all in one call. To generate on a [Thread], create a [Job] on the
## main thread (it looks up everything shared there) and call [method Job.run] on the thread.

const OCEAN: StringName = &"ocean"
const SHALLOW_WATER: StringName = &"water"
const MOUNTAINS: StringName = &"mountains"
const HILLS: StringName = &"hills"
const RIVER: StringName = &"river"

## Normalised elevation of sea level; water is below it, land above.
const SEA_LEVEL: float = 0.5
## Shares of land that become mountains / hills at mountain density 1.
const MOUNTAIN_SHARE: float = 0.15
const HILL_SHARE: float = 0.25
## Land hexes per river at river frequency 1, and per extra lake at lake frequency 1.
const LAND_PER_RIVER: float = 250.0
const LAND_PER_LAKE: float = 800.0
const MAX_LAKE_SIZE: int = 6
## Water hexes with more than this share of land nearby are shallow, not ocean.
const SHALLOW_LAND_SHARE: float = 0.08
## Spacing of a hex grid's shifted lines (rows for even-r, columns for even-q) relative to the
## spacing of hexes along them.
const LINE_SPACING: float = 0.8660254
## Patch sizes, in hexes, of terrain mixes and forests.
const PATCH_HEXES: float = 7.0
const FOREST_HEXES: float = 9.0


## Generates terrain for [param grid] using [param biomes] and the terrain variant counts in
## [param terrains] (variants are picked among the terrain's sprites; one if it has none).
static func generate(
		grid: HexGrid, settings: GenerationSettings, biomes: BiomeRegistry,
		terrains: TerrainRegistry) -> GenerationResult:
	return Job.new(grid, settings, biomes, terrains).run()


## One generation run: holds the shared state of the passes. Create it on the main thread;
## [method run] may then be called once, on any thread.
class Job:
	extends RefCounted
	var grid: HexGrid
	var settings: GenerationSettings
	var biomes: BiomeRegistry
	## Storage code (variant 0) of every terrain the passes can place, and the number of
	## sprite variants per code. Looked up in advance: [MapCell]'s tables are not thread-safe.
	var terrain_codes: Dictionary[StringName, int] = {}
	var variant_counts: Dictionary[int, int] = {}
	var rng := RandomNumberGenerator.new()
	var result: GenerationResult
	var count: int
	## Map width and height in hex spacings.
	var map_width: float
	var map_height: float
	## Noise-space position of each hex (x across the map from 0 to 1).
	var positions := PackedVector2Array()
	var is_land := PackedByteArray()
	var land_count: int = 0

	func _init(
			p_grid: HexGrid, p_settings: GenerationSettings, p_biomes: BiomeRegistry,
			p_terrains: TerrainRegistry) -> void:
		grid = p_grid.duplicate()
		settings = p_settings.duplicate()
		settings.clamp_values()
		biomes = p_biomes
		biomes.lookup_index(0.0, 0.0)  # builds the registry's lookup table now
		for id: StringName in [OCEAN, SHALLOW_WATER, MOUNTAINS, HILLS, RIVER]:
			_register_terrain(id, p_terrains)
		for biome: BiomeDefinition in biomes.biomes():
			for id: StringName in biome.terrains:
				_register_terrain(id, p_terrains)
			_register_terrain(biome.forest_terrain, p_terrains)
		rng.seed = settings.map_seed
		count = grid.cell_count()
		var is_even_q: bool = grid.offset_type == HexCoordinates.OffsetType.EVEN_Q
		map_width = grid.width * (LINE_SPACING if is_even_q else 1.0)
		map_height = grid.height * (1.0 if is_even_q else LINE_SPACING)

	## Runs every pass and returns the result, or null if [param progress] was cancelled
	## (checked between passes). Reports ratios from [param from] to [param to].
	func run(progress: JobProgress = null, from: float = 0.0, to: float = 1.0) -> GenerationResult:
		result = GenerationResult.new(grid.width, grid.height)
		var passes: Array[Callable] = [
			_compute_positions, _generate_elevation, _classify_water, _generate_climate,
			_assign_biomes, _raise_mountains, _carve_rivers_and_lakes, _plant_forests,
			_apply_variants,
		]
		for i: int in passes.size():
			if progress != null and not progress.report(lerpf(from, to, float(i) / passes.size())):
				return null
			passes[i].call()
		if progress != null and not progress.report(to):
			return null
		return result

	# --- Passes -------------------------------------------------------------------------

	func _compute_positions() -> void:
		positions.resize(count)
		if grid.offset_type == HexCoordinates.OffsetType.EVEN_Q:
			_compute_even_q_positions()
			return
		var width: float = grid.width
		var i: int = 0
		for row: int in grid.height:
			var shift: float = 0.5 * (row & 1)
			for col: int in grid.width:
				positions[i] = Vector2((col + shift) / width, row * LINE_SPACING / width)
				i += 1

	func _compute_even_q_positions() -> void:
		var i: int = 0
		for row: int in grid.height:
			for col: int in grid.width:
				var shift: float = 0.0 if (col & 1) == 1 else 0.5
				positions[i] = Vector2(col * LINE_SPACING / map_width, (row + shift) / map_width)
				i += 1

	## Continents (cones around random centres) plus fractal noise, then a land threshold
	## chosen so that exactly land_ratio of the hexes are land.
	func _generate_elevation() -> void:
		var frequency: float = lerpf(10.0, 2.5, settings.smoothness)
		var noise: FastNoiseLite = _noise(frequency, 5)
		var aspect: float = map_height / map_width
		var centers := PackedVector2Array()
		var radii := PackedFloat32Array()
		var land: float = clampf(settings.land_ratio, 0.05, 0.95)
		for c: int in settings.continent_count:
			centers.append(Vector2(rng.randf_range(0.15, 0.85), rng.randf_range(0.15, 0.85) * aspect))
			var radius: float = sqrt(aspect * land / (settings.continent_count * PI))
			radii.append(radius * lerpf(0.7, 1.5, settings.continent_size) * rng.randf_range(0.8, 1.2))
		var noise_amount: float = lerpf(0.9, 0.45, settings.continent_size) if settings.continent_count > 0 else 1.0
		var raw := PackedFloat32Array()
		raw.resize(count)
		for i: int in count:
			var p: Vector2 = positions[i]
			var shape: float = 0.0
			if not centers.is_empty():
				shape = -INF
				for c: int in centers.size():
					shape = maxf(shape, 1.0 - p.distance_to(centers[c]) / radii[c])
			raw[i] = shape + noise.get_noise_2dv(p) * noise_amount

		var land_target: int = roundi(settings.land_ratio * count)
		var sorted: PackedFloat32Array = raw.duplicate()
		sorted.sort()
		var low: float = sorted[0]
		var high: float = sorted[count - 1]
		# Land is the land_target highest hexes (ties at the threshold are rare with floats).
		var threshold: float = sorted[count - land_target] if land_target > 0 else INF
		is_land.resize(count)
		var elevation: PackedFloat32Array = result.elevation
		for i: int in count:
			var value: float = raw[i]
			if value >= threshold:
				is_land[i] = 1
				land_count += 1
				elevation[i] = SEA_LEVEL + (1.0 - SEA_LEVEL) * _ratio(value - threshold, high - threshold)
			else:
				elevation[i] = SEA_LEVEL * _ratio(value - low, minf(threshold, high) - low)
		result.elevation = elevation
		result.land_count = land_count

	## Water is ocean unless land is close (a blurred land mask), then shallow water.
	func _classify_water() -> void:
		var near_land: PackedByteArray = _blur(is_land, 1)
		var ocean: int = _code(OCEAN)
		var shallow: int = _code(SHALLOW_WATER)
		var base: PackedInt32Array = result.base
		var limit: int = roundi(SHALLOW_LAND_SHARE * 255.0)
		for i: int in count:
			if is_land[i] == 0:
				base[i] = shallow if near_land[i] > limit else ocean
		result.base = base

	## Temperature falls towards the poles (top and bottom rows) and with height; moisture
	## rises near water. Both get noise and the biases.
	func _generate_climate() -> void:
		var jitter: float = lerpf(0.05, 0.35, settings.variation)
		var temperature_noise: FastNoiseLite = _noise(4.0, 3)
		var moisture_noise: FastNoiseLite = _noise(5.0, 4)
		var water_nearby: PackedByteArray = _blur(_inverted(is_land), 3)
		var temperature: PackedFloat32Array = result.temperature
		var moisture: PackedFloat32Array = result.moisture
		var i: int = 0
		for row: int in grid.height:
			var latitude: float = 1.0 - absf(2.0 * (row + 0.5) / grid.height - 1.0)
			for col: int in grid.width:
				var p: Vector2 = positions[i]
				var height_above_sea: float = maxf(0.0, result.elevation[i] - SEA_LEVEL)
				temperature[i] = clampf(
					0.05 + latitude * 0.9 + temperature_noise.get_noise_2dv(p) * jitter
					- height_above_sea * 0.5 + settings.temperature_bias * 0.35, 0.0, 1.0)
				moisture[i] = clampf(
					0.35 + moisture_noise.get_noise_2dv(p) * (0.3 + jitter) + water_nearby[i] / 255.0 * 0.45
					+ settings.moisture_bias * 0.35, 0.0, 1.0)
				i += 1
		result.temperature = temperature
		result.moisture = moisture

	## Picks each land hex's biome by climate, then its base terrain from the biome's
	## weighted list using patchy noise (so mixes form areas, not speckles).
	func _assign_biomes() -> void:
		var all_biomes: Array[BiomeDefinition] = biomes.biomes()
		for biome: BiomeDefinition in all_biomes:
			result.biome_ids.append(biome.id)
		var patch_noise: FastNoiseLite = _noise(map_width / PATCH_HEXES, 2)
		var biome_index: PackedByteArray = result.biome
		var base: PackedInt32Array = result.base
		var codes: Dictionary[StringName, int] = {}
		for i: int in count:
			if is_land[i] == 0:
				continue
			var index: int = biomes.lookup_index(result.temperature[i], result.moisture[i])
			if index < 0:
				continue
			biome_index[i] = index
			var terrain: StringName = all_biomes[index].pick_terrain(0.5 + patch_noise.get_noise_2dv(positions[i]) * 0.9)
			if terrain.is_empty():
				continue
			var code: int = codes.get(terrain, -1)
			if code < 0:
				code = _code(terrain)
				codes[terrain] = code
			base[i] = code
		result.biome = biome_index
		result.base = base

	## The highest land (elevation mixed with ridged noise, for mountain chains) becomes
	## mountains, the next band hills.
	func _raise_mountains() -> void:
		if settings.mountain_density <= 0.0 or land_count == 0:
			return
		var ridges: FastNoiseLite = _noise(lerpf(9.0, 4.0, settings.smoothness), 4)
		ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		var score := PackedFloat32Array()
		score.resize(count)
		var land_scores := PackedFloat32Array()
		land_scores.resize(land_count)
		var n: int = 0
		for i: int in count:
			if is_land[i] == 1:
				var height: float = (result.elevation[i] - SEA_LEVEL) / (1.0 - SEA_LEVEL)
				score[i] = height * 0.55 + (ridges.get_noise_2dv(positions[i]) * 0.5 + 0.5) * 0.45
				land_scores[n] = score[i]
				n += 1
		land_scores.sort()
		var mountains: int = roundi(land_count * MOUNTAIN_SHARE * settings.mountain_density)
		var hills: int = roundi(land_count * HILL_SHARE * settings.mountain_density)
		var mountain_threshold: float = land_scores[land_count - mountains] if mountains > 0 else INF
		var hill_threshold: float = land_scores[maxi(0, land_count - mountains - hills)] if hills > 0 else INF
		var mountain_code: int = _code(MOUNTAINS)
		var hill_code: int = _code(HILLS)
		var base: PackedInt32Array = result.base
		for i: int in count:
			if is_land[i] == 0:
				continue
			if score[i] >= mountain_threshold:
				base[i] = mountain_code
			elif score[i] >= hill_threshold:
				base[i] = hill_code
		result.base = base

	## Rivers start on high ground and run downhill to water, joining other rivers; a river
	## stuck in a hollow may end in a lake. Extra lakes are scattered on low inland ground.
	func _carve_rivers_and_lakes() -> void:
		if land_count == 0:
			return
		var mountain_code: int = _code(MOUNTAINS)
		var sources := PackedInt32Array()
		for i: int in count:
			if is_land[i] == 1 and result.elevation[i] > SEA_LEVEL + (1.0 - SEA_LEVEL) * 0.4:
				sources.append(i)
		var rivers: int = roundi(settings.river_frequency * land_count / LAND_PER_RIVER)
		var river_code: int = _code(RIVER)
		# Writes go straight to result's arrays: packed arrays are copy-on-write, and a river
		# ending in a lake edits them inside _make_lake.
		for r: int in rivers:
			if sources.is_empty():
				break
			var path: PackedInt32Array = _river_path(sources[rng.randi_range(0, sources.size() - 1)], river_code)
			var marked: int = 0
			for i: int in path:
				if is_land[i] == 1 and result.base[i] != mountain_code:
					result.details[i] = river_code
					marked += 1
			if marked > 0:
				result.river_count += 1

		var lakes: int = roundi(settings.lake_frequency * land_count / LAND_PER_LAKE)
		var candidates := PackedInt32Array()
		for i: int in count:
			if is_land[i] == 1 and result.base[i] != mountain_code and result.details[i] == 0 \
					and result.elevation[i] < SEA_LEVEL + (1.0 - SEA_LEVEL) * 0.35:
				candidates.append(i)
		for l: int in lakes:
			if candidates.is_empty():
				break
			_make_lake(candidates[rng.randi_range(0, candidates.size() - 1)], rng.randi_range(1, MAX_LAKE_SIZE))

	## Follows the steepest descent from [param start]. Returns the land hexes visited.
	func _river_path(start: int, river_code: int) -> PackedInt32Array:
		var path := PackedInt32Array()
		var visited: Dictionary[int, bool] = {}
		var current: int = start
		var max_steps: int = grid.width + grid.height
		for step: int in max_steps:
			if is_land[current] == 0 or (step > 0 and result.details[current] == river_code):
				return path  # reached water or joined a river
			path.append(current)
			visited[current] = true
			var lowest: int = -1
			for neighbor: int in _neighbors(current):
				if not visited.has(neighbor) and (lowest < 0 or result.elevation[neighbor] < result.elevation[lowest]):
					lowest = neighbor
			if lowest < 0:
				break
			if result.elevation[lowest] >= result.elevation[current]:
				# A hollow: end in a lake, or flow on over the lowest rim.
				if rng.randf() < settings.lake_frequency:
					path.remove_at(path.size() - 1)
					_make_lake(current, rng.randi_range(1, MAX_LAKE_SIZE / 2))
					return path
			current = lowest
		return path

	## Floods [param size] land hexes (lowest first) from [param start] with shallow water.
	func _make_lake(start: int, size: int) -> void:
		var water: int = _code(SHALLOW_WATER)
		var mountain_code: int = _code(MOUNTAINS)
		var lake: Array[int] = [start]
		var frontier: Array[int] = [start]
		while lake.size() < size and not frontier.is_empty():
			var best: int = -1
			for cell: int in frontier:
				for neighbor: int in _neighbors(cell):
					if is_land[neighbor] == 1 and not lake.has(neighbor) and result.base[neighbor] != mountain_code \
							and (best < 0 or result.elevation[neighbor] < result.elevation[best]):
						best = neighbor
			if best < 0:
				break
			lake.append(best)
			frontier.append(best)
		for cell: int in lake:
			is_land[cell] = 0
			result.base[cell] = water
			result.details[cell] = 0
			result.objects[cell] = 0
		result.land_count -= lake.size()
		land_count = result.land_count
		result.lake_count += 1

	## Each biome's vegetation where clustered noise falls under its forest share (scaled by
	## forest density); never on water, mountains or rivers.
	func _plant_forests() -> void:
		if settings.forest_density <= 0.0:
			return
		var forest_noise: FastNoiseLite = _noise(map_width / FOREST_HEXES, 3)
		var all_biomes: Array[BiomeDefinition] = biomes.biomes()
		var mountain_code: int = _code(MOUNTAINS)
		var biome_codes: Array[int] = []
		var biome_chances := PackedFloat32Array()
		for biome: BiomeDefinition in all_biomes:
			biome_codes.append(_code(biome.forest_terrain) if not biome.forest_terrain.is_empty() else 0)
			biome_chances.append(clampf(biome.forest_chance * settings.forest_density * 2.0, 0.0, 1.0))
		var jitter: float = settings.variation * 0.3
		var objects: PackedInt32Array = result.objects
		for i: int in count:
			if is_land[i] == 0 or result.base[i] == mountain_code or result.details[i] != 0:
				continue
			var b: int = result.biome[i]
			if b >= biome_codes.size() or biome_codes[b] == 0:
				continue
			var value: float = 0.5 + forest_noise.get_noise_2dv(positions[i]) * 1.1 + (rng.randf() - 0.5) * jitter
			if value < biome_chances[b]:
				objects[i] = biome_codes[b]
		result.objects = objects

	## Gives every placed hex a random sprite variant of its terrain.
	func _apply_variants() -> void:
		result.base = _with_variants(result.base)
		result.details = _with_variants(result.details)
		result.objects = _with_variants(result.objects)

	func _with_variants(codes: PackedInt32Array) -> PackedInt32Array:
		for i: int in count:
			var code: int = codes[i]
			if code == MapCell.EMPTY:
				continue
			var variants: int = variant_counts[code]
			if variants > 1:
				codes[i] = code | rng.randi_range(0, variants - 1)
		return codes

	# --- Helpers ------------------------------------------------------------------------

	## Returns a seeded fractal noise field with [param frequency] features per map width.
	func _noise(frequency: float, octaves: int) -> FastNoiseLite:
		var noise := FastNoiseLite.new()
		noise.seed = rng.randi()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = octaves
		noise.frequency = frequency
		return noise

	## Looks up the code and variant count of terrain [param id] (ignored if empty).
	func _register_terrain(id: StringName, terrains: TerrainRegistry) -> void:
		if id.is_empty() or terrain_codes.has(id):
			return
		var code: int = MapCell.encode(MapCell.new(id))
		var definition: TerrainDefinition = terrains.get_definition(id)
		terrain_codes[id] = code
		variant_counts[code] = maxi(1, definition.variants.size()) if definition != null else 1

	## Returns the storage code (variant 0) of terrain [param id].
	func _code(id: StringName) -> int:
		return terrain_codes[id]

	## Returns the in-map neighbours of grid index [param index].
	func _neighbors(index: int) -> PackedInt32Array:
		var result_indices := PackedInt32Array()
		for hex: Vector2i in HexCoordinates.neighbors(grid.hex_at(index)):
			var neighbor: int = grid.index_of(hex)
			if neighbor >= 0:
				result_indices.append(neighbor)
		return result_indices

	## Returns 1 - mask (0/1 values) as a 0/1 mask.
	func _inverted(mask: PackedByteArray) -> PackedByteArray:
		var inverted := PackedByteArray()
		inverted.resize(mask.size())
		for i: int in mask.size():
			inverted[i] = 1 - mask[i]
		return inverted

	## Box-blurs a 0/1 mask over roughly 2^[param levels] hexes (native image halving, then
	## bilinear scaling back up). Returns 0–255 per hex.
	func _blur(mask: PackedByteArray, levels: int) -> PackedByteArray:
		var bytes := PackedByteArray()
		bytes.resize(count)
		for i: int in count:
			bytes[i] = 255 if mask[i] == 1 else 0
		var image := Image.create_from_data(grid.width, grid.height, false, Image.FORMAT_L8, bytes)
		for level: int in levels:
			if image.get_width() < 2 or image.get_height() < 2:
				break
			image.shrink_x2()
		image.resize(grid.width, grid.height, Image.INTERPOLATE_BILINEAR)
		return image.get_data()

	static func _ratio(part: float, whole: float) -> float:
		return clampf(part / whole, 0.0, 1.0) if whole > 0.0 else 0.0
