# Hexmer - Map Maker

A desktop editor for 2D hexagonal maps, built with [Godot 4](https://godotengine.org) and
typed GDScript. Paint maps by hand, generate them from a seed, or do both, then export them
as PNG.

> **Status:** in development. The editor, project files and generator work; polish and
> extensibility (Milestone 5) is in progress. See [docs/PROGRESS.md](docs/PROGRESS.md).

## Features

- **Hex maps** up to 1000 × 1000 hexes, pointy-top or flat-top.
- **Editing tools:** select, paint, fill, erase and label, with undo and redo.
- **Layers** you can add, rename, reorder, hide and lock.
- **Terrain and objects:** 12 terrains (grassland, ocean, mountains, …) and 6 objects (house,
  castle, pine trees, …), with placeholder art.
- **Sprite packs:** import a folder of images to add terrains or replace the existing art.
- **Labels and markers** attached to hexes.
- **Map generator:** continents, climate, 10 biomes, mountains, rivers, lakes and forests. The
  same seed, settings and map size give the same map, and regenerating can keep your manual
  edits.
- **PNG export** with a choice of scale, grid lines, labels and background (or transparency).
- **Readable project files:** versioned JSON with the extension `.hexmer`.

## Getting started

You need Godot 4.7 (developed with 4.7.2 stable). There are no prebuilt downloads yet.

1. Clone the repository:
   ```sh
   git clone https://github.com/woliveira82/hexmer-mapmaker.git
   ```
2. In the Godot project manager, choose **Import** and select `project.godot`.
3. Run the project (F5).

Your first map:

1. Set the size and orientation under **Map settings** and press **Apply**. This starts a new map.
2. Choose **Map → Generate…** for a generated start, or pick a terrain and paint.
3. Save with **File → Save**, or export an image with **File → Export PNG…**.

New maps and exports go to the `maps/` folder by default. Git ignores its contents.

Unsaved changes are copied to a recovery folder every 30 seconds. After a crash, the next start
offers to recover them; you can also use **File → Recover Unsaved Maps…**.

## Controls

| Action | Input |
|---|---|
| Zoom | Mouse wheel, or Ctrl++ / Ctrl+- (hold to keep zooming) |
| Pan | Middle-drag, or Space + left-drag |
| Fit the map to the window | Home |
| Select / Paint / Fill / Erase / Label tool | S / B / G / E / T |
| Add to / remove from the selection | Hold Shift / Ctrl while selecting |
| Clear the selection | Escape |
| Undo | Ctrl+Z |
| Redo | Ctrl+Y or Ctrl+Shift+Z |
| New / Open / Save / Save As | Ctrl+N / Ctrl+O / Ctrl+S / Ctrl+Shift+S |
| Generate map | Ctrl+G |
| Export PNG | Ctrl+E |
| Import sprite pack / manage packs | Ctrl+I / Ctrl+Shift+I |
| Quit | Ctrl+Q |

Fill covers the connected area of the same terrain, and stays inside the selection if there
is one.

## Sprite packs

A sprite pack is a folder of `.png` or `.webp` files named `<terrain_id>_<number>`:

```
my_pack/
  forest_0.png      replaces the art of the built-in forest
  forest_1.png      a second variant, picked at random when painting
  volcano_0.png     adds a new terrain, "Volcano"
```

Import it with **File → Import Sprite Pack…**. An optional `pack.json` sets names, categories,
colours and object placement; see
[Sprite packs](docs/FILE_FORMAT.md#sprite-packs) in the file format document.

## Known limitations

- Flat-top maps saved by earlier versions keep their slanted outline; new ones are rectangular.
- Exported images are limited to 65536 px per side. Many programs can't open images above
  16384 px per side, and very large exports take minutes (in the background).

The full list is in [docs/PROGRESS.md](docs/PROGRESS.md#known-issues).

## Development

| Folder | Contents |
|---|---|
| `scripts/core/` | Map data, hex math and project files; no UI |
| `scripts/generation/` | Seeded map generator |
| `scripts/rendering/` | Drawing on screen and to images |
| `scripts/tools/` | Editing tools and undoable commands |
| `scripts/ui/`, `scenes/` | Windows, panels and the main scene |
| `resources/` | Terrain and biome definitions, placeholder sprites |
| `tests/` | Automated tests |

Tests use [GUT](https://github.com/bitwes/Gut), which is included in `addons/`. With `godot`
on your PATH, import the project once, then run them:

```sh
godot --headless --path . --import
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
```

GUT skips test scripts that fail to parse and still reports success, so check the output for
`SCRIPT ERROR` too.

To build the Windows app on Linux or WSL, install Godot's export templates and run:

```sh
tools/build_windows.sh
```

It writes `export/Hexmer-<version>-windows.zip`; the version is `config/version` in
`project.godot`.

More documentation:

- [Product specification](docs/SPEC.md)
- [Progress and known issues](docs/PROGRESS.md)
- [Project file format](docs/FILE_FORMAT.md)

## License

[MIT](LICENSE) © 2026 Weiner Oliveira. You can use, change and share this project, including
commercially, as long as you keep the copyright notice and license text with copies of it.

Maps you make and export are yours: use them freely, including the built-in placeholder art
that appears in them, without credit. Sprite packs you import keep their own licenses.

GUT, the test library in `addons/gut/`, has [its own license](addons/gut/LICENSE.md).
