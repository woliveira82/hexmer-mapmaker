extends SceneTree
## Dev tool: writes the placeholder terrain sprites to [constant OUTPUT_DIR].
## Deterministic (fixed seeds), so re-running reproduces the same files.
## Run: godot --headless --path . -s res://tools/generate_placeholder_sprites.gd

const OUTPUT_DIR: String = "res://resources/sprite_packs/placeholder"
const SIZE: int = 64
const VARIANTS: int = 2
## Append new terrains at the end: each terrain's seed comes from its index, so existing
## sprites stay byte-identical.
const TERRAINS: Array[String] = [
	"grassland", "forest", "mountains", "water", "desert", "snow",
	"ocean", "hills", "river", "tundra", "swamp", "jungle",
]
## Object sprites (transparent background), seeded separately from the terrains. Append new
## objects at the end for the same reason.
const OBJECTS: Array[String] = ["house", "town", "castle", "ruins", "rocks", "pine_trees"]
const OBJECT_SEED_BASE: int = 50_000


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	for t: int in TERRAINS.size():
		for v: int in VARIANTS:
			var rng := RandomNumberGenerator.new()
			rng.seed = 1000 * (t + 1) + v
			var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
			call("_draw_" + TERRAINS[t], image, rng)
			_save(image, "%s_%d.png" % [TERRAINS[t], v])
	for o: int in OBJECTS.size():
		for v: int in VARIANTS:
			var rng := RandomNumberGenerator.new()
			rng.seed = OBJECT_SEED_BASE + 1000 * o + v
			var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
			image.fill(Color(0, 0, 0, 0))
			call("_draw_" + OBJECTS[o], image, rng)
			_save(image, "%s_%d.png" % [OBJECTS[o], v])
	quit()


func _save(image: Image, file_name: String) -> void:
	var path: String = OUTPUT_DIR.path_join(file_name)
	var error: Error = image.save_png(ProjectSettings.globalize_path(path))
	print("%s: %s" % [path, error_string(error)])


# --- Terrains -------------------------------------------------------------------------------

func _draw_grassland(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.50, 0.72, 0.33), 0.06)
	for i: int in 26:
		var p := _random_point(rng, 4)
		var tuft: Color = Color(0.36, 0.58, 0.22) if rng.randf() < 0.6 else Color(0.66, 0.84, 0.42)
		_line(image, p, p + Vector2i(-1, -3), tuft)
		_line(image, p, p + Vector2i(1, -3), tuft)
	for i: int in 3:
		_disc(image, _random_point(rng, 10), 1, Color(0.97, 0.90, 0.45))


func _draw_forest(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.20, 0.42, 0.20), 0.05)
	var trees: Array[Vector2i] = []
	for i: int in 7:
		trees.append(_random_point(rng, 12))
	trees.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	for p: Vector2i in trees:
		var radius: int = rng.randi_range(6, 9)
		_rect(image, Rect2i(p.x - 1, p.y + radius - 3, 3, 5), Color(0.36, 0.24, 0.14))
		_disc(image, p, radius, Color(0.10, 0.28, 0.12))
		_disc(image, p, radius - 1, Color(0.16, 0.48, 0.20))
		_disc(image, p + Vector2i(-radius / 3, -radius / 3), radius / 3, Color(0.30, 0.62, 0.30))


func _draw_mountains(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.56, 0.52, 0.45), 0.06)
	var peaks: int = rng.randi_range(1, 2)
	for i: int in peaks:
		var base_y: int = rng.randi_range(44, 54)
		var half: int = rng.randi_range(14, 20)
		var peak := Vector2i(rng.randi_range(18, 46) if peaks > 1 else 32, base_y - half * 2 + rng.randi_range(0, 6))
		var left := Vector2i(peak.x - half, base_y)
		var right := Vector2i(peak.x + half, base_y)
		var foot := Vector2i(peak.x + rng.randi_range(-3, 3), base_y)
		_triangle(image, peak, left, foot, Color(0.70, 0.66, 0.60))
		_triangle(image, peak, foot, right, Color(0.42, 0.38, 0.34))
		var cap: float = 0.3
		var cap_left := Vector2i(Vector2(peak).lerp(Vector2(left), cap).round())
		var cap_right := Vector2i(Vector2(peak).lerp(Vector2(right), cap).round())
		_triangle(image, peak, cap_left, cap_right, Color(0.95, 0.96, 0.98))


func _draw_water(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.20, 0.45, 0.76), 0.04)
	for i: int in 9:
		var p := _random_point(rng, 6)
		var length: int = rng.randi_range(6, 12)
		var crest: Color = Color(0.55, 0.75, 0.95) if rng.randf() < 0.7 else Color(0.14, 0.36, 0.64)
		for x: int in length:
			var y: int = p.y + roundi(sin(TAU * float(x) / length) * 1.5)
			_plot(image, Vector2i(p.x + x, y), crest)


func _draw_desert(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.88, 0.78, 0.50), 0.05)
	for i: int in 4:
		var y0: int = rng.randi_range(10, 54)
		var phase: float = rng.randf() * TAU
		for x: int in SIZE:
			var y: int = y0 + roundi(sin(phase + x * 0.12) * 3.0)
			_plot(image, Vector2i(x, y), Color(0.76, 0.63, 0.36))
			_plot(image, Vector2i(x, y - 1), Color(0.95, 0.88, 0.64))
	for i: int in 2:
		_disc(image, _random_point(rng, 10), 1, Color(0.55, 0.45, 0.30))


func _draw_snow(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.90, 0.94, 0.98), 0.03)
	for i: int in 5:
		var p := _random_point(rng, 8)
		_disc(image, p, rng.randi_range(3, 6), Color(0.80, 0.87, 0.95))
	for i: int in 6:
		var p := _random_point(rng, 6)
		var flake: Color = Color(1.0, 1.0, 1.0)
		_line(image, p + Vector2i(-2, 0), p + Vector2i(2, 0), flake)
		_line(image, p + Vector2i(0, -2), p + Vector2i(0, 2), flake)


func _draw_ocean(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.10, 0.25, 0.52), 0.03)
	for i: int in 7:
		var p := _random_point(rng, 6)
		var length: int = rng.randi_range(8, 14)
		for x: int in length:
			var y: int = p.y + roundi(sin(TAU * float(x) / length) * 1.5)
			_plot(image, Vector2i(p.x + x, y), Color(0.24, 0.42, 0.70))


func _draw_hills(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.55, 0.66, 0.36), 0.05)
	for i: int in 3:
		var center := Vector2i(rng.randi_range(14, 50), rng.randi_range(26, 50))
		var radius: int = rng.randi_range(9, 13)
		for y: int in range(-radius, 1):
			for x: int in range(-radius, radius + 1):
				if x * x + y * y * 3 <= radius * radius:
					var lit: bool = x < -y / 2
					_plot(image, center + Vector2i(x, y), Color(0.62, 0.72, 0.40) if lit else Color(0.44, 0.54, 0.28))


## Transparent overlay: a winding stream, drawn over the base terrain on a details layer.
func _draw_river(image: Image, rng: RandomNumberGenerator) -> void:
	image.fill(Color(0, 0, 0, 0))
	var phase: float = rng.randf() * TAU
	var amplitude: float = rng.randf_range(4.0, 8.0)
	for y: int in SIZE:
		var x: int = 32 + roundi(sin(phase + y * 0.15) * amplitude)
		for dx: int in range(-6, 7):
			var bank: bool = absi(dx) >= 5
			_plot(image, Vector2i(x + dx, y), Color(0.35, 0.30, 0.20, 0.8) if bank else Color(0.25, 0.52, 0.85))
		if rng.randf() < 0.2:
			_plot(image, Vector2i(x + rng.randi_range(-3, 3), y), Color(0.70, 0.85, 1.0))


func _draw_tundra(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.66, 0.68, 0.58), 0.05)
	for i: int in 6:
		_disc(image, _random_point(rng, 8), rng.randi_range(2, 4), Color(0.88, 0.91, 0.94))
	for i: int in 14:
		var p := _random_point(rng, 4)
		_line(image, p, p + Vector2i(0, -2), Color(0.50, 0.52, 0.36))


func _draw_swamp(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.36, 0.42, 0.26), 0.05)
	for i: int in 6:
		_disc(image, _random_point(rng, 10), rng.randi_range(3, 6), Color(0.24, 0.36, 0.34))
	for i: int in 16:
		var p := _random_point(rng, 4)
		_line(image, p, p + Vector2i(rng.randi_range(-1, 1), -4), Color(0.50, 0.58, 0.28))


func _draw_jungle(image: Image, rng: RandomNumberGenerator) -> void:
	_fill_speckled(image, rng, Color(0.08, 0.30, 0.12), 0.05)
	for i: int in 12:
		var p := _random_point(rng, 8)
		var radius: int = rng.randi_range(5, 8)
		_disc(image, p, radius, Color(0.06, 0.40, 0.14))
		_disc(image, p + Vector2i(-1, -1), radius - 2, Color(0.16, 0.56, 0.20))
		_line(image, p, p + Vector2i(radius, -radius / 2), Color(0.30, 0.66, 0.24))


# --- Drawing helpers ------------------------------------------------------------------------

# --- Objects (transparent background, drawn whole above the terrain) -----------------------

const WALL: Color = Color(0.86, 0.80, 0.66)
const WALL_SHADE: Color = Color(0.66, 0.60, 0.48)
const ROOF: Color = Color(0.70, 0.26, 0.20)
const ROOF_SHADE: Color = Color(0.52, 0.18, 0.14)
const STONE: Color = Color(0.62, 0.62, 0.64)
const STONE_SHADE: Color = Color(0.42, 0.42, 0.46)
const OUTLINE: Color = Color(0.16, 0.13, 0.11)


## A small house: walls, a gabled roof, a door. [param size] is the wall width.
func _house_at(image: Image, base: Vector2i, size: int, roof: Color) -> void:
	var wall := Rect2i(base.x - size / 2, base.y - size * 2 / 3, size, size * 2 / 3)
	_rect(image, wall.grow(1), OUTLINE)
	_rect(image, wall, WALL)
	_rect(image, Rect2i(wall.position.x + wall.size.x * 2 / 3, wall.position.y, wall.size.x / 3, wall.size.y), WALL_SHADE)
	var peak := Vector2i(base.x, wall.position.y - size / 2)
	_triangle(image, peak + Vector2i(0, -1), Vector2i(wall.position.x - 3, wall.position.y + 1), Vector2i(wall.end.x + 2, wall.position.y + 1), OUTLINE)
	_triangle(image, peak, Vector2i(wall.position.x - 2, wall.position.y), Vector2i(wall.end.x + 1, wall.position.y), roof)
	_triangle(image, peak, Vector2i(base.x, wall.position.y), Vector2i(wall.end.x + 1, wall.position.y), roof.darkened(0.25))
	_rect(image, Rect2i(base.x - 1, base.y - size / 3, maxi(size / 5, 2), size / 3), OUTLINE)


func _draw_house(image: Image, rng: RandomNumberGenerator) -> void:
	var roof: Color = ROOF if rng.randf() < 0.6 else Color(0.40, 0.30, 0.22)
	_house_at(image, Vector2i(32, 48), rng.randi_range(18, 22), roof)


func _draw_town(image: Image, rng: RandomNumberGenerator) -> void:
	var spots: Array[Vector2i] = [Vector2i(20, 34), Vector2i(44, 32), Vector2i(26, 52), Vector2i(46, 54)]
	for p: Vector2i in spots:
		var roof: Color = ROOF if rng.randf() < 0.7 else ROOF_SHADE
		_house_at(image, p + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2)), rng.randi_range(11, 14), roof)


func _tower(image: Image, rect: Rect2i) -> void:
	_rect(image, rect.grow(1), OUTLINE)
	_rect(image, rect, STONE)
	_rect(image, Rect2i(rect.position.x + rect.size.x * 2 / 3, rect.position.y, rect.size.x / 3, rect.size.y), STONE_SHADE)
	for x: int in range(rect.position.x, rect.end.x, 4):
		_rect(image, Rect2i(x, rect.position.y - 3, 2, 3), STONE)


func _draw_castle(image: Image, rng: RandomNumberGenerator) -> void:
	var wall := Rect2i(14, 34, 36, 18)
	_tower(image, wall)
	var keep_height: int = rng.randi_range(26, 32)
	_tower(image, Rect2i(24, 52 - keep_height, 16, keep_height))
	_tower(image, Rect2i(10, 26, 9, 26))
	_tower(image, Rect2i(45, 26, 9, 26))
	_rect(image, Rect2i(29, 42, 6, 10), OUTLINE)
	_line(image, Vector2i(32, 52 - keep_height - 4), Vector2i(32, 52 - keep_height - 12), OUTLINE)
	_rect(image, Rect2i(33, 52 - keep_height - 12, 7, 4), ROOF if rng.randf() < 0.5 else Color(0.25, 0.40, 0.75))


func _draw_ruins(image: Image, rng: RandomNumberGenerator) -> void:
	for i: int in 4:
		var x: int = 12 + i * 11 + rng.randi_range(-2, 2)
		var height: int = rng.randi_range(8, 26)
		_rect(image, Rect2i(x - 1, 52 - height - 1, 8, height + 1), OUTLINE)
		_rect(image, Rect2i(x, 52 - height, 6, height), STONE if i % 2 == 0 else STONE_SHADE)
	for i: int in 6:
		_disc(image, Vector2i(rng.randi_range(12, 52), rng.randi_range(50, 56)), rng.randi_range(1, 2), STONE_SHADE)


func _draw_rocks(image: Image, rng: RandomNumberGenerator) -> void:
	var count: int = rng.randi_range(3, 4)
	for i: int in count:
		var p := Vector2i(rng.randi_range(18, 46), rng.randi_range(34, 50))
		var radius: int = rng.randi_range(5, 9)
		_disc(image, p, radius + 1, OUTLINE)
		_disc(image, p, radius, STONE_SHADE)
		_disc(image, p + Vector2i(-radius / 3, -radius / 3), radius * 2 / 3, STONE)


func _draw_pine_trees(image: Image, rng: RandomNumberGenerator) -> void:
	var trees: Array[Vector2i] = []
	for i: int in rng.randi_range(3, 4):
		trees.append(Vector2i(rng.randi_range(16, 48), rng.randi_range(36, 54)))
	trees.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	for p: Vector2i in trees:
		var height: int = rng.randi_range(20, 28)
		var half: int = height / 3
		_rect(image, Rect2i(p.x - 1, p.y - 3, 3, 4), Color(0.36, 0.24, 0.14))
		_triangle(image, Vector2i(p.x, p.y - height - 1), Vector2i(p.x - half - 1, p.y - 2), Vector2i(p.x + half + 1, p.y - 2), OUTLINE)
		_triangle(image, Vector2i(p.x, p.y - height), Vector2i(p.x - half, p.y - 3), Vector2i(p.x + half, p.y - 3), Color(0.12, 0.38, 0.20))
		_triangle(image, Vector2i(p.x, p.y - height), Vector2i(p.x, p.y - 3), Vector2i(p.x + half, p.y - 3), Color(0.08, 0.28, 0.15))


func _fill_speckled(image: Image, rng: RandomNumberGenerator, color: Color, amount: float) -> void:
	for y: int in SIZE:
		for x: int in SIZE:
			var shade: float = rng.randf_range(-amount, amount)
			image.set_pixel(x, y, Color(color.r + shade, color.g + shade, color.b + shade))


func _random_point(rng: RandomNumberGenerator, margin: int) -> Vector2i:
	return Vector2i(rng.randi_range(margin, SIZE - 1 - margin), rng.randi_range(margin, SIZE - 1 - margin))


func _plot(image: Image, p: Vector2i, color: Color) -> void:
	if p.x >= 0 and p.x < SIZE and p.y >= 0 and p.y < SIZE:
		image.set_pixelv(p, color)


func _rect(image: Image, rect: Rect2i, color: Color) -> void:
	image.fill_rect(rect.intersection(Rect2i(0, 0, SIZE, SIZE)), color)


func _line(image: Image, from: Vector2i, to: Vector2i, color: Color) -> void:
	var steps: int = maxi(absi(to.x - from.x), absi(to.y - from.y))
	for i: int in steps + 1:
		var t: float = float(i) / maxi(steps, 1)
		_plot(image, Vector2i(Vector2(from).lerp(Vector2(to), t).round()), color)


func _disc(image: Image, center: Vector2i, radius: int, color: Color) -> void:
	for y: int in range(-radius, radius + 1):
		for x: int in range(-radius, radius + 1):
			if x * x + y * y <= radius * radius:
				_plot(image, center + Vector2i(x, y), color)


func _triangle(image: Image, a: Vector2i, b: Vector2i, c: Vector2i, color: Color) -> void:
	var polygon := PackedVector2Array([Vector2(a), Vector2(b), Vector2(c)])
	var bounds := Rect2i(a, Vector2i.ZERO).expand(b).expand(c)
	for y: int in range(bounds.position.y, bounds.end.y + 1):
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			if Geometry2D.is_point_in_polygon(Vector2(x, y), polygon):
				_plot(image, Vector2i(x, y), color)
