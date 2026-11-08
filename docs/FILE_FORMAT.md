# Hexmer project file format

Project files are UTF-8 JSON with the extension `.hexmer`. Written and read by
`scripts/core/map_serializer.gd` (`MapSerializer`).

## Version history
| `format_version` | Changes |
|---|---|
| 1 | First version: map settings, metadata, terrain sources, terrain table, layers with run-length cell rows, editor state. |

Files with a higher `format_version` than the app supports are refused with an error
(never partially loaded). When the format changes, bump `FORMAT_VERSION`, keep reading
older versions, and add a row above.

## Example
```json
{
	"format_version": 1,
	"app": "Hexmer - Map Maker",
	"map": {
		"width": 4,
		"height": 2,
		"orientation": "pointy_top",
		"hex_size": [32.0, 32.0],
		"seed": "12345"
	},
	"metadata": { "name": "My map" },
	"terrain_sources": ["res://resources/terrain"],
	"terrains": ["water", "forest"],
	"layers": [
		{
			"id": 1,
			"name": "Base terrain",
			"visible": true,
			"locked": false,
			"rows": ["2:1:0 1:0:0 1:2:2", "3:0:0 1:1:1"]
		}
	],
	"editor": {}
}
```

## Fields
| Key | Type | Required | Meaning |
|---|---|---|---|
| `format_version` | integer | yes | File format version (currently 1). |
| `app` | string | no | Writer name; informational only. |
| `map.width`, `map.height` | integer 1–4096 | yes | Map size in even-r offset columns × rows (width × height ≤ 16 777 216). |
| `map.orientation` | `"pointy_top"` \| `"flat_top"` | yes | Hex orientation. |
| `map.hex_size` | `[x, y]` positive numbers | yes | Hex centre-to-corner size in map units. |
| `map.seed` | string (decimal integer) | no (default `"0"`) | Map seed. A string, because JSON numbers lose precision above 2^53; a plain integer number is also accepted. |
| `metadata` | object | no | Free-form map metadata (`name`, `description`, …), kept as-is. |
| `terrain_sources` | list of strings | no | Terrain library folders (Godot resource paths) the terrain IDs come from. |
| `terrains` | list of unique, non-empty strings | yes | Terrain table: the terrain IDs used, numbered from **1** in list order. Numbered in order of first use when saving. |
| `layers` | non-empty list | yes | Layers bottom first (index 0 is drawn first). |
| `layers[].id` | integer ≥ 1, unique | yes | Stable layer ID. New layers get IDs above the highest loaded one. |
| `layers[].name` | string | yes | Display name. |
| `layers[].visible` | bool | no (default true) | Layer shown. |
| `layers[].locked` | bool | no (default false) | Layer locked against editing. |
| `layers[].rows` | list of `height` strings | yes | Cell content, see below. |
| `editor` | object | no | Editor/camera preferences, kept as-is. The editor writes `"camera": {"position": [x, y], "zoom": z}` (map-space centre, 1.0 = 100 %) and restores it on open; missing or malformed values just fit the map. |

Unknown extra keys are ignored.

## Cell rows
Each layer has one string per even-r offset row (row 0 first). A row is a space-separated
list of runs `count:terrain:variant`, left to right (column 0 first):
- `count` ≥ 1 hexes in a row share the same content; the counts of a row must add up to
  exactly `map.width`.
- `terrain` is `0` for an empty hex, otherwise a 1-based index into `terrains`.
- `variant` (0–65535) picks the sprite variant; it is ignored for empty hexes (write `0`).

Example for width 4: `"2:1:0 1:0:0 1:2:2"` = two hexes of terrain 1 variant 0, one empty
hex, one hex of terrain 2 variant 2.

Even-r offset `(col, row)` converts to axial as `q = col - (row + (row & 1)) / 2` (integer division), `r = row`.
Bounds are always even-r for now (flat-top maps included); see `docs/PROGRESS.md`.

## Missing terrains and sprites
Terrain IDs are kept exactly as saved even if no loaded terrain definition matches them;
such hexes render as a magenta placeholder and are saved back unchanged. A variant beyond
the sprites a terrain has wraps around when drawing; the saved value is not changed.

## Errors
Loading validates the whole file before building the map. Invalid JSON, a missing or
newer `format_version`, wrong field types, out-of-range values, unknown terrain indexes,
duplicate layer IDs, or rows whose runs don't add up to the width all fail the load with
a message naming the field (and layer/row). Nothing is partially loaded.

Saving writes `<path>.tmp` and then renames it over the target, so a failed save does
not damage an existing file.
