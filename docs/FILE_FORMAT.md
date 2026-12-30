# Hexmer project file format

Project files are UTF-8 JSON with the extension `.hexmer`. Written and read by
`scripts/core/map_serializer.gd` (`MapSerializer`).

## Version history
| `format_version` | Changes |
|---|---|
| 1 | First version: map settings, metadata, terrain sources, terrain table, layers with run-length cell rows, editor state. |
| 2 | Optional `generation` object: settings of the last procedural generation applied. Version 1 files still load (no generation settings). |
| 3 | Optional `sprite_packs` list: external sprite pack folders the map uses. Older files still load (no packs). |
| 4 | Optional `layers[].annotations` list: labels and markers anchored to hexes. Older files still load (no annotations). |
| 5 | `map.offset`: how columns and rows are laid out. New flat-top maps use `"even_q"` and are rectangular. Older files still load as `"even_r"`, with every hex where it was (so their flat-top maps stay slanted). |

Files with a higher `format_version` than the app supports are refused with an error
(never partially loaded). When the format changes, bump `FORMAT_VERSION`, keep reading
older versions, and add a row above.

## Example
```json
{
	"format_version": 5,
	"app": "Hexmer - Map Maker",
	"map": {
		"width": 4,
		"height": 2,
		"orientation": "pointy_top",
		"offset": "even_r",
		"hex_size": [32.0, 32.0],
		"seed": "12345"
	},
	"metadata": { "name": "My map" },
	"terrain_sources": ["res://resources/terrain"],
	"sprite_packs": ["packs/fantasy", "D:/art/hex_forests"],
	"terrains": ["water", "forest"],
	"layers": [
		{
			"id": 1,
			"name": "Base terrain",
			"visible": true,
			"locked": false,
			"rows": ["2:1:0 1:0:0 1:2:2", "3:0:0 1:1:1"],
			"annotations": [
				{ "q": 1, "r": 0, "text": "Old Mill", "marker": "star", "color": "#ffcc00ff", "size": 1.5 }
			]
		}
	],
	"generation": {
		"seed": "12345", "land_ratio": 0.45, "continent_count": 3, "continent_size": 0.5,
		"mountain_density": 0.4, "forest_density": 0.5, "river_frequency": 0.4,
		"lake_frequency": 0.3, "smoothness": 0.5, "temperature_bias": 0, "moisture_bias": 0,
		"variation": 0.5
	},
	"editor": {}
}
```

## Fields
| Key | Type | Required | Meaning |
|---|---|---|---|
| `format_version` | integer | yes | File format version (currently 5). |
| `app` | string | no | Writer name; informational only. |
| `map.width`, `map.height` | integer 1–4096 | yes | Map size in offset columns × rows (width × height ≤ 16 777 216). |
| `map.orientation` | `"pointy_top"` \| `"flat_top"` | yes | Hex orientation. |
| `map.offset` | `"even_r"` \| `"even_q"` | no (default `"even_r"`) | Offset coordinates of the map's columns and rows, see "Cell rows". `"even_q"` needs `"flat_top"`. |
| `map.hex_size` | `[x, y]` positive numbers | yes | Hex centre-to-corner size in map units. |
| `map.seed` | string (decimal integer) | no (default `"0"`) | Map seed. A string, because JSON numbers lose precision above 2^53; a plain integer number is also accepted. |
| `metadata` | object | no | Free-form map metadata (`name`, `description`, …), kept as-is. |
| `terrain_sources` | list of strings | no | Terrain library folders (Godot resource paths) the terrain IDs come from. |
| `sprite_packs` | list of non-empty strings | no (default `[]`) | Sprite pack folders (see below) in load order; later packs win. Written relative to the project file's folder when they share a drive/root (`/` separators), absolute otherwise. Relative paths are resolved against the project file's folder when loading. |
| `terrains` | list of unique, non-empty strings | yes | Terrain table: the terrain IDs used, numbered from **1** in list order. Numbered in order of first use when saving. |
| `layers` | non-empty list | yes | Layers bottom first (index 0 is drawn first). |
| `layers[].id` | integer ≥ 1, unique | yes | Stable layer ID. New layers get IDs above the highest loaded one. |
| `layers[].name` | string | yes | Display name. |
| `layers[].visible` | bool | no (default true) | Layer shown. |
| `layers[].locked` | bool | no (default false) | Layer locked against editing. |
| `layers[].rows` | list of `height` strings | yes | Cell content, see below. |
| `layers[].annotations` | list of objects | no (default `[]`) | Labels and markers on this layer, see below. Written only for layers that have some. |
| `generation` | object | no (default `{}`) | Settings of the last procedural generation applied to the map, empty if it was never generated (see below). |
| `editor` | object | no | Editor/camera preferences, kept as-is. The editor writes `"camera": {"position": [x, y], "zoom": z}` (map-space centre, 1.0 = 100 %) and restores it on open; missing or malformed values just fit the map. |

Unknown extra keys are ignored.

## Cell rows
Each layer has one string per offset row (row 0 first). A row is a space-separated
list of runs `count:terrain:variant`, left to right (column 0 first):
- `count` ≥ 1 hexes in a row share the same content; the counts of a row must add up to
  exactly `map.width`.
- `terrain` is `0` for an empty hex, otherwise a 1-based index into `terrains`.
- `variant` (0–65535) picks the sprite variant; it is ignored for empty hexes (write `0`).

Example for width 4: `"2:1:0 1:0:0 1:2:2"` = two hexes of terrain 1 variant 0, one empty
hex, one hex of terrain 2 variant 2.

Offset `(col, row)` converts to axial `(q, r)` by `map.offset` (integer division):
- `"even_r"` (even rows shifted right): `q = col - (row + (row & 1)) / 2`, `r = row`.
- `"even_q"` (even columns shifted down): `q = col`, `r = row - (col + (col & 1)) / 2`.

## Annotations
Each annotation is a label and/or marker on one hex; a layer has at most one per hex.
They belong to their layer: hidden layers hide them, locked layers can't edit them, and
they are drawn above all terrain and objects (bottom layer first). Saved sorted by row, then
column.

| Key | Type | Required | Meaning |
|---|---|---|---|
| `q`, `r` | integers | yes | Axial coordinates of a hex inside the map. |
| `text` | string, ≤ 200 characters | no (default `""`) | Label text; surrounding spaces are trimmed. |
| `marker` | `"none"` \| `"circle"` \| `"square"` \| `"diamond"` \| `"triangle"` \| `"star"` \| `"cross"` | no (default `"none"`) | Marker symbol at the hex centre; the label goes under it. |
| `color` | HTML colour string (`#rrggbb` or `#rrggbbaa`) | no (default `"#ffffffff"`) | Colour of the text and the marker. |
| `size` | number 0.25–4 | no (default 1) | Scale of text and marker. At 1 the text is 0.6 × `hex_size.y` tall and the marker radius 0.4 × the smaller hex size component. |

An annotation with neither text nor a marker, two on the same hex of one layer, or a hex
outside the map fail the load.

## Generation settings
`generation` holds the generator settings (`GenerationSettings.to_dict()`): `seed` (a decimal
string, like `map.seed`), `land_ratio`, `continent_count` (0–12), `continent_size`,
`mountain_density`, `forest_density`, `river_frequency`, `lake_frequency`, `smoothness`,
`variation` (0–1), `temperature_bias` and `moisture_bias` (−1 to 1). Whole numbers are written
as integers. Missing or out-of-range values fall back to defaults / are clamped when used;
the object itself is kept as saved. Generation is deterministic, so with the same generator
and terrain/biome library these settings reproduce the generated map; the editor uses that
to tell manual edits apart from generated hexes ("Keep edits").

## Sprite packs
A sprite pack is a plain folder on disk (outside the app) loaded at runtime by
`scripts/core/sprite_pack.gd` (`SpritePack`). It is not part of the project file; the file
only stores the folder path.

**Naming convention.** Each `.png` or `.webp` named `<terrain_id>_<n>` is variant `n` of
that terrain (variants ordered by number); `<terrain_id>.png` alone is one variant. IDs use
lowercase letters, digits and `_`, starting with a letter (`pine_forest_0.png`). Other
image names are skipped with a warning; non-image files are ignored. Sprites over
2048 px on a side are skipped. Subfolders are not read.

**Optional `pack.json`.**
```json
{
	"name": "Fantasy pack",
	"terrains": [
		{"id": "volcano", "name": "Volcano", "category": "Mountains", "color": "#a03020"},
		{"id": "lava", "variants": ["lava_dark.png", "lava_bright.png"], "random_rotation": true},
		{"id": "windmill", "kind": "object", "scale": 0.8, "offset": [0, -0.2], "random_flip": true},
		{"id": "water", "name": "Sea"}
	]
}
```
| Field | Meaning |
|---|---|
| `name` | Pack name shown to the user (default: folder name). |
| `terrains[].id` | Terrain ID (required). |
| `terrains[].name` / `category` | Palette name and category. |
| `terrains[].color` | Placeholder colour `#rrggbb` (used when a sprite is missing, and in low-detail views and the generation preview). |
| `terrains[].variants` | Explicit sprite files, in variant order. Without it, the naming convention is used for that ID. |
| `terrains[].kind` | `"terrain"` (default: fills the hexagon, sprite clipped to it) or `"object"` (whole sprite with transparency, drawn above all terrain: houses, trees, rocks). |
| `terrains[].scale` | Objects: sprite size as a fraction of the hex's 2·size square, 0.1–2 (default 1). |
| `terrains[].offset` | Objects: `[x, y]` shift of the sprite centre in hex sizes, each −1 to 1 (e.g. `[0, -0.25]` lifts it). |
| `terrains[].random_flip` / `random_rotation` | `true` mirrors the sprite on about half the hexes / turns it by a multiple of 60°. Picked from the hex coordinates, so a hex always looks the same; nothing is stored in the project file. |

A broken `pack.json` (invalid JSON, `terrains` not a list) fails the whole pack; bad
entries, missing files and unreadable images are skipped with a warning.

**Where packs are remembered.** Besides the project's `sprite_packs`, the app keeps the
folders imported with File → Import Sprite Pack… in `user://sprite_packs.json`
(`{"packs": ["C:/art/fantasy", ...]}`), loads them at startup and lists them in new maps.
Opening a map loads its packs too (missing folders are reported).

**Applying a pack.** A terrain whose ID already exists is **re-skinned**: the pack's
sprites (if it has any) and the manifest fields it sets replace the existing ones, the
rest is kept, and the ID is unchanged, so existing maps and the generator use the new art.
A new ID becomes a new terrain: name from the ID (`pine_forest` → "Pine Forest"), category
"Imported" and the average colour of its first sprite, unless the manifest says otherwise.
A new ID with neither sprites nor a colour is skipped.

## Missing terrains and sprites
Terrain IDs are kept exactly as saved even if no loaded terrain definition matches them;
such hexes render as a magenta placeholder and are saved back unchanged. A variant beyond
the sprites a terrain has wraps around when drawing; the saved value is not changed.

## Errors
Loading validates the whole file before building the map. Invalid JSON, a missing or
newer `format_version`, wrong field types, out-of-range values, unknown terrain indexes,
duplicate layer IDs, invalid annotations, or rows whose runs don't add up to the width all fail the load with
a message naming the field (and layer/row). Nothing is partially loaded.

Saving writes `<path>.tmp` and then renames it over the target, so a failed save does
not damage an existing file.
