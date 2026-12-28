class_name TerrainDefinition
extends Resource
## A terrain or feature type that cells refer to by [member id].
## Sprite data lives here, never in the cells. [member color] is the placeholder used when
## there are no sprites or a sprite is missing.

## TERRAIN fills the hexagon (sprite clipped to it). OBJECT draws the whole sprite (with
## transparency, [member sprite_scale] and [member sprite_offset]) above all terrain hexes.
enum Kind { TERRAIN, OBJECT }

const MIN_SPRITE_SCALE: float = 0.1
const MAX_SPRITE_SCALE: float = 2.0
## Number of rotation steps (60° each).
const ROTATION_STEPS: int = 6
## Hex fraction an OBJECT without sprites is drawn at (a small placeholder hexagon).
const OBJECT_PLACEHOLDER_SCALE: float = 0.5

## Unique ID stored in map cells and project files, e.g. &"grassland".
@export var id: StringName
## Name shown in the palette.
@export var display_name: String
## Palette category, e.g. "Grassland" or "Water".
@export var category: String
## Placeholder fill colour when no sprite is available.
@export var color: Color = Color.MAGENTA
## Visual variants; a cell's variant index picks one. May be empty.
@export var variants: Array[Texture2D] = []

@export_group("Placement")
## How cells of this type are drawn.
@export var kind: Kind = Kind.TERRAIN
## OBJECT only: sprite size as a fraction of the hex's 2·size bounding square.
@export_range(MIN_SPRITE_SCALE, MAX_SPRITE_SCALE, 0.05) var sprite_scale: float = 1.0
## OBJECT only: sprite centre offset from the hex centre, in hex sizes (x right, y down;
## (0, -0.25) lifts the sprite by a quarter of the hex size).
@export var sprite_offset: Vector2 = Vector2.ZERO
## Mirror the sprite horizontally on about half of the hexes.
@export var random_flip: bool = false
## Rotate the sprite by a multiple of 60° per hex.
@export var random_rotation: bool = false


## Returns the texture for [param variant], or null if there is none.
## Out-of-range variants wrap, so a cell keeps rendering if a pack has fewer variants.
func get_variant_texture(variant: int) -> Texture2D:
	if variants.is_empty():
		return null
	return variants[posmod(variant, variants.size())]


## Returns true if this is an OBJECT (drawn above terrain, not clipped to the hex).
func is_object() -> bool:
	return kind == Kind.OBJECT


## Returns the placement of this sprite on [param hex] as an index:
## rotation step (0–5) + [constant ROTATION_STEPS] × flipped (0/1). Fixed per hex (a hash of
## its coordinates), so it is the same on screen, in exports and after save/load, and needs no
## storage. 0 when neither [member random_rotation] nor [member random_flip] is set.
func placement_index(hex: Vector2i) -> int:
	if not random_rotation and not random_flip:
		return 0
	var h: int = hex_hash(hex)
	var rotation: int = (h % ROTATION_STEPS) if random_rotation else 0
	var flipped: int = ((h / ROTATION_STEPS) % 2) if random_flip else 0
	return rotation + ROTATION_STEPS * flipped


## Returns the 2D transform of placement [param index] around the sprite centre: rotation by
## step × 60° after an optional horizontal mirror. Maps sprite-local offsets to map offsets.
static func placement_transform(index: int) -> Transform2D:
	var rotation: int = index % ROTATION_STEPS
	var flipped: bool = index >= ROTATION_STEPS
	var mirror := Transform2D(Vector2(-1.0 if flipped else 1.0, 0.0), Vector2(0.0, 1.0), Vector2.ZERO)
	return Transform2D(rotation * TAU / ROTATION_STEPS, Vector2.ZERO) * mirror


## Returns a non-negative hash of [param hex] that is stable across runs and platforms.
static func hex_hash(hex: Vector2i) -> int:
	var h: int = (hex.x * 0x27D4EB2D) ^ (hex.y * 0x165667B1) ^ 0x5BD1E995
	h = (h ^ (h >> 15)) * 0x2C1B3C6D
	h = (h ^ (h >> 12)) * 0x297A2D39
	h = h ^ (h >> 15)
	return h & 0x7FFFFFFF
