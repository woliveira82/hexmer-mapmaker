class_name GenerationSettings
extends RefCounted
## Knobs for [MapGenerator]. All ratios are 0–1 unless noted. Together with the map size,
## the same settings always generate the same map.

## Seed for every random choice and noise field.
var map_seed: int = 0
## Share of hexes that are land (exact up to rounding).
var land_ratio: float = 0.45
## Number of continents (0 = land shaped by noise alone, e.g. archipelagos).
var continent_count: int = 3
## Continent size: small and broken up (0) to large and solid (1).
var continent_size: float = 0.5
## Share of land that becomes mountains and hills (0 = none).
var mountain_density: float = 0.4
## Forest cover scale; 0.5 gives each biome its own forest share, 1 doubles it.
var forest_density: float = 0.5
## Number of rivers, relative to the land area.
var river_frequency: float = 0.4
## Number of lakes, relative to the land area; also how often rivers end in lakes.
var lake_frequency: float = 0.3
## Large, smooth features (1) to small, busy ones (0).
var smoothness: float = 0.5
## Shifts the whole climate: -1 colder, +1 hotter.
var temperature_bias: float = 0.0
## Shifts the whole climate: -1 drier, +1 wetter.
var moisture_bias: float = 0.0
## How much noise breaks up climate and forest edges.
var variation: float = 0.5

const KEYS: Array[String] = [
	"land_ratio", "continent_count", "continent_size", "mountain_density", "forest_density",
	"river_frequency", "lake_frequency", "smoothness", "temperature_bias", "moisture_bias",
	"variation",
]
const MAX_CONTINENTS: int = 12


## Returns a copy.
func duplicate() -> GenerationSettings:
	var copy := GenerationSettings.new()
	copy.apply_dict(to_dict())
	return copy


## Returns the settings as JSON-compatible values (the seed as a string: JSON numbers lose
## precision above 2^53).
func to_dict() -> Dictionary:
	var data: Dictionary = {"seed": str(map_seed)}
	for key: String in KEYS:
		data[key] = get(key)
	return data


## Sets every known, well-typed key present in [param data] (values are clamped to their
## ranges); ignores the rest.
func apply_dict(data: Dictionary) -> void:
	var seed_value: Variant = data.get("seed")
	if seed_value is String and seed_value.is_valid_int():
		map_seed = seed_value.to_int()
	elif seed_value is int or (seed_value is float and seed_value == floorf(seed_value)):
		map_seed = int(seed_value)
	for key: String in KEYS:
		var value: Variant = data.get(key)
		if value is float or value is int:
			set(key, int(value) if key == "continent_count" else float(value))
	clamp_values()


## Clamps every value to its valid range.
func clamp_values() -> void:
	land_ratio = clampf(land_ratio, 0.0, 1.0)
	continent_count = clampi(continent_count, 0, MAX_CONTINENTS)
	for key: String in ["continent_size", "mountain_density", "forest_density", "river_frequency",
			"lake_frequency", "smoothness", "variation"]:
		set(key, clampf(get(key), 0.0, 1.0))
	temperature_bias = clampf(temperature_bias, -1.0, 1.0)
	moisture_bias = clampf(moisture_bias, -1.0, 1.0)
