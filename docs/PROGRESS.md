# Progress

## Setup — done
- Godot 4.7.2 stable (app launched from the Windows editor; headless tests run from WSL).
- GUT 9.7.1 installed and enabled; headless runner works.
- Renderer: GL Compatibility (2D-only app; no 3D physics engine configured).
- Name: "Hexmer - Map Maker".
- Offset layout decision: even-r (pointy-top) and even-q (flat-top, since Milestone 5).

## Milestone 1 — Hex grid foundation — done (manual acceptance passed)
- [x] Step 1: core hex math (`scripts/core/`), 22 tests green
  - `HexCoordinates`: axial↔cube, cube rounding, distance, neighbours, lines, even-r offset.
  - `HexLayout`: pointy/flat orientation, hex size, origin; hex↔pixel, corners.
  - `HexGrid`: finite width × height bounds in even-r offset space.
- [x] Step 2: chunked grid renderer + main scene, 28 tests green
  - `HexMapRenderer` splits the map into 16 × 16 offset-cell `HexGridChunk`s (49 nodes for
    100 × 100); each chunk draws its outlines with one `draw_multiline` call.
  - `HexGrid.cells_in_offset_rect()` for chunk queries.
  - `scenes/main/main.tscn` (set as main scene): 100 × 100 pointy-top grid, camera fitted
    to the map. Map size/orientation/hex size are exports on the Main node.
- [x] Step 3: viewport camera, 37 tests green
  - `MapCamera` (`scripts/ui/map_camera.gd`): wheel zoom toward cursor (clamped 1 %–800 %),
    middle-drag or Space + left-drag pan, Home fits the map.
  - InputMap actions in project.godot: `camera_zoom_in/out`, `camera_pan`,
    `camera_pan_hold`, `camera_fit`, `editor_primary` (left click, for tools).
- [x] Step 4a: hover/click picking + status bar, 48 tests green
  - `EditorController` (`scripts/tools/`): hovered/selected hex from map-space positions,
    `hovered_changed` / `selected_changed` signals. Clicking off the map clears the selection.
  - `HexHighlight` (`scripts/rendering/`): hover (white) and selection (amber) outlines,
    constant on-screen width at any zoom.
  - `StatusBar` (`scenes/editor/status_bar.tscn`): hovered hex, selected hex (axial +
    even-r offset), map size/orientation, zoom %.
  - `test_main_scene.gd` checks the acceptance criteria headless: 100 × 100 map loads, and
    clicking identifies hexes (corners included) in both orientations.
- [x] Step 4b: map settings panel, 52 tests green
  - `MapSettingsPanel` (`scenes/editor/map_settings_panel.tscn`, top-right): width/height
    (1–1000), orientation, hex size (4–256 px), Apply → `settings_applied` signal.
  - `Main.rebuild_map()` swaps in a new grid/layout, redraws, refits the camera and
    updates the status bar. `EditorController.set_map()` clears hover and selection.
  - Renderer frees old chunks immediately (no orphan nodes after a rebuild).
- [x] Manual acceptance check in the Windows editor.

## Milestone 2 — Sprite painting and layers — done (manual acceptance passed)
- [x] Step 1: core map data + terrain library, 65 tests green
  - `TerrainDefinition` (Resource): id, display name, category, placeholder colour, sprite
    variants (wrap on out-of-range index; none → placeholder).
  - `TerrainRegistry`: id → definition, categories, loads `.tres` folders; unknown IDs
    resolve to null so cells keep their logical data.
  - Starter terrains in `resources/terrain/` (grassland, forest, mountains, water, desert,
    snow): colours only, no sprite art yet.
  - `MapData`: grid, layout, `map_seed`, ordered layers (index 0 = bottom) with
    add/insert/remove/move/rename/visible/locked; per-layer sparse cells; `set_cells()`
    batches edits into one `cells_changed` signal. `MapData.create_default()` adds the six
    spec layers. `MapCell` (terrain_id + variant) is immutable by convention.
- [x] Step 2: undo/redo, 75 tests green
  - `EditCommand` (`scripts/tools/`): `do()` / `undo()` / `is_empty()` / `get_description()`.
  - `SetCellsCommand`: before/after of only the affected hexes on one layer.
    `paint()` / `erase()` factories skip out-of-bounds and unchanged hexes and return an
    empty command on locked or missing layers. `merge()` folds a drag stroke into one step.
  - `UndoStack`: `execute()`, `push_done()` (for strokes applied live), undo/redo,
    redo cleared on new edits, `max_size` (200), `changed` signal, descriptions.
  - Tests: round trips, layer isolation, locked layers, merged strokes, 40 random edits
    undone/redone back to identical snapshots.
- [x] Step 3: chunked terrain renderer, 87 tests green
  - `TerrainRenderer` + `TerrainChunk` (`scripts/rendering/`): 16 × 16 offset-cell chunks
    under the grid. Each chunk draws visible layers bottom first; per layer, one
    `RenderingServer.canvas_item_add_triangle_array` call per texture plus one for
    textureless hexes. Sprites are UV-mapped onto the hex (works for both orientations).
  - Placeholders: definition colour when a terrain has no sprites; magenta for unknown IDs
    (cell data kept).
  - `cells_changed` redraws only the touched chunks; `layers_changed` redraws all.
  - `MapData.fill_layer()`. `Main` owns `MapData` + `TerrainRegistry`; new maps (and
    Map settings → Apply) fill the base layer with `default_terrain` (grassland).
- [x] Manual check in the Windows editor (step 3): validated.
- [x] Step 4: palette, paint/erase, undo/redo, 107 tests green
  - `EditorController` now takes `MapData` + `TerrainRegistry` (`grid`/`layout` are
    getters). Owns the `UndoStack`, `active_tool` (SELECT/PAINT/ERASE), `active_terrain`,
    `active_layer_id` (bottom layer until the layer panel exists).
  - Strokes: `primary_pressed/dragged/released`; drags fill gaps with `HexCoordinates.line`;
    each hex is painted once per stroke; a stroke is one undo step. Painting a hex that
    already has the active terrain keeps its variant. New hexes get a random sprite variant.
    Undo/redo or switching tool mid-stroke ends the stroke first. `set_map` clears history.
  - `TerrainPalette` (`scenes/editor/terrain_palette.tscn`, top-left): Select/Paint/Erase,
    Undo/Redo (disabled when unavailable, tooltips name the edit + shortcut), terrain list
    with sprite icons (colour swatch if no sprite). Picking a terrain switches to Paint.
    Palette controls take no keyboard focus (Space would press them; list search would eat
    B/E/S). Clicking the map releases focus from panel fields.
  - InputMap: `edit_undo` Ctrl+Z, `edit_redo` Ctrl+Y / Ctrl+Shift+Z, `tool_select` S,
    `tool_paint` B, `tool_erase` E (logical keys, matched exactly).
  - Mouse release is caught in `_input`, so a stroke ends even if released over a panel.
- [x] Manual check in the Windows editor (step 4): validated.
- [x] Large-map performance, 115 tests green
  - Both renderers take `set_view(view_rect, zoom)` from the camera (`MapCamera.get_view_rect()`);
    chunks outside the view are hidden, and Godot skips drawing hidden chunks until shown.
  - Low detail: below 4 px on-screen hex radius, terrain chunks draw a one-pixel-per-hex
    image (top visible layer's colour) and the grid is hidden. `HexGridChunk` builds its
    outlines on first draw. Empty layers are skipped when building.
  - `MapData.fill_layer()` writes directly and emits `layer_content_changed(layer_id)`
    instead of a per-hex `cells_changed`. `HexLayout.hexes_bounds()` for chunk bounds.
  - 1000 × 1000 Apply: ~15 s → ~2.8 s. Hiding a layer while zoomed in: ~9 s → ~12 ms.
- [x] Step 5: layer panel, 142 tests green
  - Undoable commands (`scripts/tools/`): `AddLayerCommand`, `RemoveLayerCommand` (keeps the
    layer and its cells, undo re-inserts it with the same ID and index), `MoveLayerCommand`,
    `RenameLayerCommand`. Paint history stays valid across delete + undo.
  - `EditorController`: `add_layer()` (above the active layer, becomes active, free
    "Layer N" name), `delete_layer()` (never the last one), `move_layer()`, `rename_layer()`
    (trimmed, blank refused), `set_layer_visible/locked()` (view state, not undo steps),
    `active_layer_changed` signal. Deleting the active layer (or undoing its creation)
    activates the layer below. Paint/erase do nothing on hidden or locked layers
    (`can_edit_active_layer()`).
  - `LayerPanel` (`scenes/editor/layer_panel.tscn`, right column under Map settings): rows
    top first with Show / name / Lock; click a name to activate, double-click to rename;
    Name field (Enter or focus loss renames); Add / Delete / Up / Down, disabled when
    not applicable. Rebuilt from `MapData.layers_changed`, so it follows undo/redo.
  - Status bar shows the active layer, flagged "(hidden)" / "(locked)".
  - `main.tscn`: Map settings and Layers panels now sit in `UI/RightColumn`.
- [x] Manual check in the Windows editor (step 5): validated.
- [x] Step 6a: selection tool, 158 tests green
  - `HexSelection` (`scripts/core/`): set of axial hexes; `apply(hexes, mode)` with
    REPLACE / ADD / SUBTRACT; `offset_rect_between()` (even-r, inclusive); `outline()` draws
    only edges whose neighbour isn't selected (groups and holes work);
    `offset_rect_outline()` visits only the rectangle's border, for cheap drag previews.
  - `EditorController.selection` replaces `selected_hex`; signals `selection_changed` and
    `selection_preview_changed(rect, mode, active)`. Select tool: click = one hex, drag =
    even-r rectangle (clipped to the map, applied on release), off-map click clears.
    Switching tool mid-drag applies the drag; clearing cancels it. Selection is view state
    (not undoable) and survives painting; replaced maps start with none.
  - InputMap: `selection_add` Shift, `selection_subtract` Ctrl (wins if both held),
    `selection_clear` Escape. The Select button's tooltip lists them.
  - `HexHighlight` draws the selection outline and the drag rectangle (red when
    subtracting) as precomputed `draw_multiline` segments. Status bar: "Selected: N hexes".
- [x] Step 6b: fill tool, 168 tests green
  - `FillTool` (`scripts/tools/fill_tool.gd`): `region()` is a breadth-first flood fill over
    shared edges on one layer, matching terrain ID (empty matches empty, variants ignored),
    bounded by the map and by the selection when there is one. `fill()` builds one
    `SetCellsCommand` ("Fill N hexes") with a random sprite variant per hex.
  - `EditorController.Tool.FILL` / `fill_at()`: active layer only; nothing on hidden or locked
    layers, on clicks outside a non-empty selection, or when the region already has the
    active terrain. One undo step.
  - Palette: Fill button (panel widened to 240 px); InputMap `tool_fill` G. Picking a terrain
    keeps Fill active (switches to Paint from Select/Erase as before).
- [x] Manual check in the Windows editor (step 6: selection + fill).
- [x] Automated acceptance test, 169 tests green: `test_milestone2_acceptance.gd` drives the
  main scene through palette/layer-panel signals: paints water, fills desert inside a
  selection, paints forest on Natural objects, adds a layer with snow, erases forest; checks
  layer separation and that several sprite textures are drawn; undoes all 6 steps back to
  the exact starting map and redoes them to the exact finished map.
- [x] Milestone 2 manual acceptance in the Windows editor.
- [x] Large-map storage refactor, 178 tests green
  - `MapCell` codes: an int per cell (0 = empty, terrain index << 16 | variant). Terrain
    indexes are interned process-wide, a runtime detail never written to files.
    `MapCell.decode()` returns shared instances, so reads never allocate.
  - `MapLayer` stores one code per hex in a `PackedInt32Array` indexed by
    `HexGrid.index_of()` (row * width + col); `get_cell`/`set_cell` API unchanged; bulk
    `get_codes()` (a copy), `write_codes()`, `fill_all()`. `MapData.set_codes()` for bulk
    edits; above `LARGE_EDIT_HEXES` (4096) it emits `layer_content_changed` instead of a hex list.
  - `SetCellsCommand` keeps packed index/before/after arrays; `from_codes()` for bulk
    commands; `is_empty()` is one array comparison.
  - `FillTool.region()` is a scanline fill over codes, returns grid indices.
  - `HexSelection(width, height)` is a byte mask with per-row counts; `apply_offset_rect()`;
    `outline()` only checks the end hexes of rows that are full along with both neighbours.
  - Chunks get bounds from `HexLayout.offset_rect_bounds()` (8 hexes) and build their hex
    lists on first draw.
  - Note: GDScript shares packed arrays by reference (assignment, return, arguments);
    snapshot with `duplicate()`.
  - `tools/benchmark_large_map.gd` prints timings. 1000 × 1000, before → after: fill whole
    layer 7.4 s → 0.7 s; undo/redo 2.1 s → 0.16 s; select all 0.55 s → 0.08 s; its outline
    1.0 s → 0.03 s; fill in selection 7.8 s → 0.75 s; new map 0.66 s → 0.01 s; renderer
    setup 1.0 s → 0.14 s.
- [x] Placeholder sprites: 64 × 64 PNGs, two variants per starter terrain, in
  `resources/sprite_packs/placeholder/`, linked as `variants` in each terrain `.tres`.
  Generated deterministically by `tools/generate_placeholder_sprites.gd`
  (`godot --headless --path . -s res://tools/generate_placeholder_sprites.gd`, then `--import`).
  Square, orientation-agnostic textures: the renderer should UV-map them onto the hex polygon.

## Milestone 3 — Project persistence — done (manual acceptance passed)
- [x] Step 1: `MapSerializer` (`scripts/core/`), 195 tests green
  - Versioned JSON (`format_version` 1, `.hexmer`), documented in `docs/FILE_FORMAT.md`:
    map size/orientation/hex size, seed (as a string: JSON numbers lose precision above
    2^53), metadata, terrain sources, a terrain ID table, layers (id, name, visible,
    locked) with one run-length string per even-r row (`count:terrain:variant`), and a
    free-form `editor` object for camera/preferences.
  - `to_dict` / `to_json` (deterministic: same map ⇒ same text), `save_file` (writes
    `.tmp` then renames, so a failed save keeps the old file), `from_json` / `from_dict` /
    `load_file` return a `LoadResult` (`map`, `editor_state`, `error`). The whole file is
    validated first; any problem fails the load with a message naming the field/layer/row.
    Newer format versions are refused. Unknown terrain IDs are kept.
  - `MapData.metadata`, `MapData.terrain_sources`; `MapLayer.set_all_codes()` for bulk loads.
  - 1000 × 1000 with random variants everywhere: save 0.77 s (3 MB), load 0.69 s
    (`tools/benchmark_large_map.gd`).
- [x] Step 2: New / Open / Save / Save As in the editor, 214 tests green
  - `MapDocument` (`scripts/tools/`): current map, file path, `is_dirty` (any cell, layer
    content or layer-stack/flag change marks it dirty; save/open marks it clean), `title()`.
  - `ProjectFiles` (`scripts/ui/`, node in `main.tscn`): Open / Save As `FileDialog`s
    (native where the OS supports it, `*.hexmer` filter), `guard(action, doing)` asks
    "Save / Don't save / Cancel" before discarding unsaved work (Save on an untitled map goes
    through Save As, then continues), `save_to()` / `open_path()` show errors in a message
    box; a failed open leaves the current map untouched.
  - `TopBar` (`scenes/editor/top_bar.tscn`): File menu (New, Open…, Save, Save As…, Quit) and
    the document title ("name*" when unsaved); the window title follows it. Palette and
    right column moved down to make room.
  - InputMap: `file_new` Ctrl+N, `file_open` Ctrl+O, `file_save` Ctrl+S, `file_save_as`
    Ctrl+Shift+S, `file_quit` Ctrl+Q (menu item shortcuts built from the InputMap events).
  - `Main`: `new_map()` (current size/orientation/hex size), `open_map()` (syncs Map settings,
    loads the map's terrain folders into the registry, restores the camera from
    `editor.camera`, else fits), `get_editor_state()`. New, Map settings → Apply, Quit and
    closing the window all go through the unsaved-changes prompt.
  - Opening warns about terrain IDs not in the library and terrain folders not found; those
    hexes keep their data, show the magenta placeholder and save back unchanged.
  - `LoadResult.terrain_ids` (the file's terrain table).
  - `test_project_files.gd` covers Milestone 3 acceptance headless: a flat-top map with
    painted layers, a renamed/hidden/locked/reordered layer and a moved camera is saved,
    replaced and reopened; the saved JSON, settings, drawn sprites and camera all match.
- [x] Manual check in the Windows editor (step 2: File menu, dialogs, unsaved prompt, reopen).
- [x] Step 3: PNG export, 230 tests green
  - `MapImageRenderer` (`scripts/rendering/`, RefCounted): renders visible layers bottom
    first into an `Image` on the CPU, so it works headless, is independent of the window and
    is pixel-testable and deterministic. Each sprite variant / placeholder colour is resized
    (Lanczos) to the hex box and clipped to the hexagon once; each hex is then one native
    `Image.blend_rect`. Hexes are grown by 0.5 px so rounded positions leave no seams.
    Optional grid lines (a hex-edge ring stamp), background colour or transparency, margin.
    Sprites are mapped like on screen (texture spans the hex's 2·size square).
  - Limits: 16384 px per side and 134 megapixels (`max_scale()` gives the largest scale);
    larger requests are refused with a message. About 70 ns per output pixel: a 1000 × 1000
    map exports at up to ~24 % scale (hexes ~8 px wide) in ~10 s.
  - `ExportDialog` (`scripts/ui/`, in `main.tscn`): scale %, hex width, grid lines,
    transparent background or colour, resulting size (Export disabled when too large);
    "Export…" asks for a `.png` name (native dialog where supported), shows "Exporting…"
    while rendering, then reports success or the error. Small maps start at 100 %, large ones
    at the largest allowed scale.
  - File menu: Export PNG… (`file_export_png`, Ctrl+E).
- [x] Milestone 3 manual acceptance (including PNG export) in the Windows editor.

## Milestone 4 — Procedural generation — done (manual acceptance passed)
- [x] Step 1: generator core (`scripts/generation/`), 246 tests green
  - Six new starter terrains with placeholder sprites: ocean, hills, river (transparent
    overlay for the details layer), tundra, swamp, jungle. Added to the end of the sprite
    tool's list, so the existing sprites are byte-identical.
  - `BiomeDefinition` (Resource): temperature/moisture range, weighted base terrains,
    forest terrain + share. `BiomeRegistry`: loads `resources/biomes/`, 64 × 64 climate lookup
    table (nearest range, ties to the first). Ten starter biomes: polar, tundra, boreal, cold
    steppe, temperate forest, wetland, steppe, desert, savanna, tropical jungle.
  - `GenerationSettings`: seed, land ratio, continent count/size, mountain, forest, river and
    lake amounts, smoothness, temperature/moisture bias, variation; `to_dict` / `apply_dict`
    (clamped, seed as a string) for saving later.
  - `MapGenerator.generate(grid, settings, biomes, terrains) -> GenerationResult`: passes
    elevation (continent cones + fractal noise, land threshold at the exact land-ratio
    quantile) → ocean / shallow water (blurred land mask) → temperature (latitude, height,
    noise, bias) and moisture (noise, nearby water, bias) → biome + base terrain (patchy noise
    over the biome's weights) → mountains / hills (top elevation + ridged noise quantiles) →
    rivers (steepest descent from high ground to water, joining rivers, may end in lakes) and
    extra lakes → forests (clustered noise under each biome's share; never on water, mountains
    or rivers) → random sprite variants. All randomness from one seeded
    `RandomNumberGenerator`; noise seeds come from it.
  - `GenerationResult`: elevation / temperature / moisture / biome fields and cell codes for
    the base, details (rivers) and natural objects (forests) layers; land, river, lake counts.
  - Timings: 100 × 60 in 48 ms, 300 × 180 in 0.25 s, 1000 × 600 in 2.5 s.
  - Tests: identical output for the same seed and settings (also after `randomize()`),
    different output for other seeds/settings, exact land ratio, full base coverage with
    valid variants, mountain/forest/river controls, climate biases, tiny maps, biome lookup.
- [x] Step 2a: applying a generation, settings in the project file, 257 tests green
  - `GenerateCommand` (`scripts/tools/`): applies a `GenerationResult` as one undo step to the
    "Base terrain" (falls back to the bottom layer), "Terrain details" and "Natural objects"
    layers; locked or missing layers are skipped and listed. Records the settings and seed on
    the map (`MapData.generation`, `map_seed`); undo restores them.
  - Modes: REPLACE overwrites the target layers. KEEP_EDITS keeps manual edits: hexes whose
    terrain differs from the previous generation, which `previous_result()` regenerates from
    the saved settings (generation is deterministic). A never-generated map treats the base
    layer's most common terrain as background fill and keeps everything else. Variants are
    ignored when comparing.
  - `EditorController.apply_generation()`.
  - File format 2: optional `generation` object (format 1 still loads). Whole numbers in it are
    written and read as ints, so save → load → save gives the same text.
  - 1000 × 600: building the command 0.2–0.4 s, applying 0.1 s (generation itself 2.8 s).
- [x] Step 2b: Generate dialog, 270 tests green
  - `GenerateDialog` (`scripts/ui/`, in `main.tscn`): Map menu → Generate… (`map_generate`,
    Ctrl+G). Map size (read-only; changed in Map settings), seed + Random, the 11 generator
    settings (percent spin boxes; continents 0–12; temperature/moisture −100 to 100 %),
    "Keep manual edits" (default) / "Replace everything".
  - Preview: `GenerationPreview` (`scripts/rendering/`) draws one pixel per hex in terrain
    colours from `GenerateCommand.codes_after()` for the visible layers, so it shows exactly
    what Apply writes, Keep edits included. Summary: land %, rivers, lakes, hexes changed,
    manual edits kept, locked/missing layers. Maps up to 100 000 hexes preview automatically
    0.25 s after a change; larger ones use the Preview button ("Generating…" while it runs).
  - Apply is enabled only while the preview matches the settings; it runs the previewed
    command as one undo step ("Generate map") and warns about skipped layers. Reopening the
    dialog shows the map's saved generation settings.
  - `TopBar` has a Map menu (`press_map_item()`); File/Map menus share `_fill_menu()`.
  - `test_generate_dialog.gd` covers the Milestone 4 acceptance headless: generate, save,
    reopen (settings restored), regenerate with the same seed and settings on a new map ⇒
    identical layers; painting on the generated map and regenerating with Keep edits keeps it.
  - 1000 × 600 preview ≈ 3.5 s (generation 2.8 s, command 0.3 s, image 0.4 s).
- [x] Milestone 4 manual acceptance in the Windows editor.

## Milestone 5 — Polish and extensibility (in progress)
- Design (agreed): packs are external folders; naming convention `<terrain_id>_<n>.png/.webp`
  plus optional `pack.json`; a pack terrain with an existing ID re-skins it (later packs win);
  packs are stored in the project file (relative where possible) and in an app-wide library.
- [x] Step 1a: sprite pack core, 290 tests green
  - `SpritePack` (`scripts/core/`): `load_folder()` reads the convention files and optional
    manifest (name, per-terrain name/category/colour/explicit variants) into `Entry`s with
    `ImageTexture`s loaded at runtime (`Image.load_from_file`). Bad files/entries become
    `warnings`; a missing folder or broken manifest sets `error`. Sprites over 2048 px are
    skipped. New terrains without a colour get their first sprite's alpha-weighted average.
    `relative_path()` / `resolve_path()` for project-relative pack paths (drive-aware).
  - `TerrainRegistry.replace()` (keeps palette position) and `apply_pack()` → `PackChanges`
    (added / re-skinned). Re-skins copy the definition, never modify the shared `.tres`.
  - `MapData.sprite_packs` (absolute paths). File format 3: optional `sprite_packs`, written
    relative to the project file's folder by `save_file`, resolved on `load_file`.
    Documented in `docs/FILE_FORMAT.md` ("Sprite packs").
- [x] Step 1b: importing packs in the editor, 300 tests green
  - `SpritePackLibrary` (`scripts/tools/`): the session's packs. `import_folder()` applies a
    pack and remembers it in `user://sprite_packs.json` (`{"packs": [...]}`); importing a
    loaded folder again re-applies it (picks up edited sprites). `load_remembered()` at
    startup, `ensure_loaded()` for a map's packs (each folder once per session; missing and
    failed packs reported, not remembered), `forget()` (no UI yet).
  - File → Import Sprite Pack… (`file_import_sprite_pack`, Ctrl+I): folder dialog (native where
    supported) in `ProjectFiles`. `Main.import_sprite_pack()` records the pack in the map
    (unsaved change), refreshes the palette (keeps the active terrain highlighted) and redraws
    the map, then reports "N new terrains, M re-skinned" plus up to 8 warnings.
  - New maps list the session's loaded packs. Opening a map loads its packs; missing folders
    are reported with the other open warnings (their terrains keep their data, show
    placeholders, and save back unchanged). Problems with remembered packs are shown once
    after startup.
  - `Main.sprite_pack_list_path` export (tests use their own list file).
- [x] Manual check in the Windows editor (step 1: import a folder of PNGs, re-skin a starter
  terrain, save, reopen, missing pack).
- [x] Step 1c: sprite pack manager, 308 tests green
  - File → Sprite Packs… (`file_sprite_packs`, Ctrl+Shift+I) opens `SpritePackDialog`
    (`scripts/ui/`, in `main.tscn`): one row per remembered pack, then the map's other packs:
    name, terrain count, used by (Library / This map), status (Loaded / Folder not found /
    Error: …), folder path as tooltip and under the list. Import… / Reload / Remove… (Reload
    and Remove need a selection). Remove asks for confirmation. The dialog only emits
    signals; `Main.reload_sprite_pack()` / `remove_sprite_pack()` do the work and refresh it.
  - `SpritePackLibrary` caches loaded packs and rebuilds the registry (`TerrainRegistry.clear()`
    + `base_loader` for starter terrains and terrain folders + remaining packs in load order),
    so `remove()` drops the pack's new terrains and undoes its re-skins exactly, and `reload()`
    re-reads one pack from disk keeping its place in the order (a folder that no longer loads
    is unloaded; a missing one loads once it is back). Re-importing a loaded folder reloads it.
    `pack_infos()` describes packs for the list.
  - Removing a pack also removes it from the map (unsaved change); hexes keep their terrain IDs
    and show placeholders. If the active terrain disappears, the first terrain becomes active.

- [x] Step 2a: objects and sprite placement, 323 tests green
  - Design (defaults, not discussed): objects are cells on any layer (one per hex per layer), so
    paint / fill / erase / undo / save work unchanged; annotations (labels, markers) come next.
  - `TerrainDefinition`: `kind` TERRAIN / OBJECT, `sprite_scale` (0.1–2), `sprite_offset` (hex
    sizes), `random_flip`, `random_rotation` (60° steps). `placement_index(hex)` comes from a
    fixed integer hash of the coordinates, so placement is identical on screen, in exports and
    after reopening, with no file format change.
  - On screen: `TerrainRenderer` keeps a second set of chunks (`TerrainChunk.object_pass`) added
    after all ground chunks, so objects that reach past their hex or chunk are never covered by
    terrain; objects always draw above terrain hexes on any layer. Object chunks stay visible a
    little beyond the view. Ground hexes rotate/mirror through their UVs. Objects without a sprite
    draw a half-size hexagon in their colour; low detail ignores objects.
  - PNG export: terrain pass then object pass; each (cell, placement) stamp is built once
    (bilinear resampling for rotated/mirrored sprites).
  - Starter objects (`resources/terrain/13–18`): House, Town, Castle, Ruins (Settlements), Rocks,
    Pine Trees (Natural objects); transparent 64 × 64 placeholders from
    `tools/generate_placeholder_sprites.gd` (terrain sprites unchanged byte-for-byte).
  - Pack manifests: `kind`, `scale`, `offset`, `random_flip`, `random_rotation` (documented in
    `docs/FILE_FORMAT.md`); a re-skin changes only the fields it names.
  - Fix: the terrain palette now ends above the status bar and its list scrolls (it ran off the
    bottom of the window with 18 terrains); selecting a terrain scrolls it into view.
  - Fix: `ExportDialog` freed its sibling dialogs while the scene was being torn down (crash
    when freeing the main scene after awaiting frames).
- [x] Step 2a manual check: paint objects on Settlements / Natural objects, export PNG.
- [x] Step 2b-1: annotation data and file format 4, 338 tests green
  - Design (defaults, not discussed): an annotation is a label and/or marker anchored to one
    hex of a layer (at most one per hex per layer), so layer visibility, locking, delete/undo
    and order apply to it. Sizes are relative to the hex size (labels scale with the map).
  - `MapAnnotation` (`scripts/core/`): immutable text (trimmed, ≤ 200 chars), marker
    (none / circle / square / diamond / triangle / star / cross), colour, size (0.25–4) plus
    shared geometry (`text_height`, `marker_radius`, `text_center_offset`, `marker_polygon`).
  - `MapLayer` stores annotations by hex; `MapData.get/set_annotation()` and the
    `annotations_changed(layer_id, hex)` signal (marks the document dirty).
  - `SetAnnotationCommand` (`scripts/tools/`): add / edit / delete one hex's annotation; undo
    restores the old one.
  - File format 4: optional `layers[].annotations` (axial `q`/`r`, `text`, `marker`, `color`,
    `size`), validated on load; documented in `docs/FILE_FORMAT.md` ("Annotations").
- [x] Step 2b-2: Label tool, dialog and on-screen rendering, 349 tests green
  - `EditorController.Tool.ANNOTATE` (palette "Label" button, `tool_annotate`, T). Clicking a hex
    emits `annotation_requested` for the topmost visible, unlocked layer that already has an
    annotation there, else the active layer (nothing if it is hidden or locked).
    `set_annotation()` applies an edit as one undo step.
  - `AnnotationDialog` (`scripts/ui/`, in `main.tscn`): text (Enter confirms), marker, colour,
    size %, Delete for existing ones. Clearing text and marker deletes. New labels reuse the
    last marker / colour / size.
  - `AnnotationRenderer` (`scripts/rendering/`): one node draws all annotations of visible
    layers above the grid, culled to the view; markers are outlined polygons, text is outlined
    and rasterised at screen resolution (sharp at any zoom); labels under 5 px are skipped.
  - Palette tool buttons are now a 3-column grid (five tools).
- [x] Default folders, 352 tests green: untitled maps open / save in `maps/` (next to the
  project; next to the executable in exported builds; created on demand, git-ignored except
  `maps/.gdignore`, which stops Godot importing exported PNGs). Saved maps use their own
  folder. The first PNG export of a session starts in `maps/`, later ones where the last went.
- [ ] Step 2b manual check: add / edit / delete labels and markers, undo, hide/lock the layer,
  save and reopen.
- [x] Step 2b-3: annotations in PNG export, 359 tests green
  - `AnnotationPainter` (`scripts/rendering/`): paints the visible layers' annotations above
    the grid. Text is shaped with `TextLine` and each glyph (and its outline glyph) is copied
    from the font's glyph cache (`TextServer.font_get_texture_image` / `font_get_glyph_uv_rect`),
    so it works headless; same font, geometry and outline as on screen. Markers are rasterised
    with 3 × 3 anti-aliasing and an outline. Glyph and marker stamps are cached per export.
    Labels under 4 px are skipped; fonts are capped at 1024 px.
  - Export dialog: "Draw labels and markers" (on by default; `Settings.show_annotations`).
- [x] Step 3a: GPU low-detail terrain for large maps, 361 tests green
  - `LowDetailTerrain` (`scripts/rendering/`, child of `TerrainRenderer`): when hexes are under
    4 px on screen, all chunks are hidden and each visible layer is one map-sized rectangle
    whose shader (`low_detail_terrain.gdshader`) finds the exact hex under each pixel
    (pixel → axial → cube rounding → even-r, as `HexLayout` / `HexCoordinates`) and colours it
    from a palette texture (one texel per interned terrain index; objects transparent,
    unknown IDs magenta). Layer cell codes go to the GPU with native copies only
    (`get_codes().to_byte_array()` → RGBA8 image); edits mark the layer dirty and upload once
    per frame, only while zoomed out. Replaces the per-chunk GDScript images
    (`TerrainChunk.low_detail` / `build_low_detail_image()` removed).
  - `MapCell.terrain_index_count()` / `terrain_id_at()` for the palette.
  - Measured on a 1000 × 1000 map with two filled layers (GL Compatibility, WSLg, GTX 1660):
    switching to low detail ≈ 0.4 s once (was 7.3 s headless with the old path), a full-layer
    fill ≈ 80 ms, single-hex edits 1.5–7 ms after the first upload (~75 ms GPU warm-up).
  - Verified on a real renderer in both orientations: hexes are exact (selection outlines line
    up); the old quarter-hex placement error is gone.
- [ ] Step 3a manual check (Windows): zoom out on a 1000 × 1000 map, generate / fill / paint
  while zoomed out, toggle layers, import or remove a sprite pack.
- [x] Step 3b: PNG export on a worker thread, 367 tests green
  - `MapImageRenderer` is split in two: `prepare()` (main thread) copies layer codes, sprites
    and glyphs; `render_prepared()` / `write_png()` use only that copy on a `Thread`.
    `progress()`, `is_writing()`, `cancel()` are mutex-guarded. `AnnotationPainter` is split the
    same way (`prepare()` / `blend()`). `render()` / `export_png()` still do it all, blocking.
  - `ProgressDialog` (`scripts/ui/`, reusable): modal message, bar and Cancel. `ExportDialog`
    polls the thread each frame; `export_cancelled` is emitted instead of `export_finished`.
    Quitting is ignored while an export runs (cancel it first).
  - The PNG is written to `<name>.png.tmp` and renamed, so a failed or cancelled export leaves
    an existing file untouched.
  - Output is unchanged (same pixels as before in both orientations at three scales).
    Measured on WSLg with a 1000 × 1000 map: main thread blocked ≈ 30 ms at the start, worst
    frame 27 ms while exporting, cancel ≈ 25 ms (cancelling during the PNG write waits for it,
    ≈ 2.5 s for 60 megapixels).
- [ ] Step 3b manual check (Windows): export a large map, watch the bar, cancel, export over an
  existing file.
- [x] Step 3c: map generation on a worker thread, 376 tests green
  - `GenerationJob` (`scripts/ui/`): one preview (terrain, `GenerateCommand`, preview image).
    Created on the main thread, where it copies layer codes and settings; `run()` uses only
    those copies. `JobProgress` (`scripts/core/`): mutex-guarded progress and cancel flag.
  - `MapGenerator.Job` looks up every terrain code and variant count up front, because
    `MapCell`'s static tables are not thread-safe. `GenerateCommand.create()` is now
    `plan()` (main thread) + `build()` (any thread); `GenerationPreview` got
    `terrain_colors()` + `render_with_colors()` for the same reason.
  - Generate dialog: maps over 100 000 hexes show a progress bar, and Preview turns into Stop.
    Changing a setting or closing the dialog cancels; changing Keep / Replace restarts.
  - Results are unchanged (same maps, commands and previews for 12 size / seed combinations).
    Measured on WSLg at 1000 × 1000: main thread blocked ≈ 20 ms at the start, worst frame
    28 ms; preview ≈ 6 s, ≈ 10 s when Keep manual edits regenerates the previous generation.
    Cancelling takes effect between generator passes (≈ 1 s at that size).
- [ ] Step 3c manual check (Windows): preview a large map, Stop, change settings while it runs,
  close the dialog while it runs, apply.
- [x] Step 3d: PNG export in strips, 380 tests green
  - Limits are now 65536 px per side and 4295 megapixels (were 16384 px and 134 megapixels).
    `MapImageRenderer.write_png()` renders strips of 16 megapixels, visiting only the hexes that
    can touch each strip (`_stamp_reach()`), and appends them to one file, so memory use doesn't
    grow with the image. Pixels don't depend on the strip size (tested in both orientations).
  - `PngStripWriter` (`scripts/rendering/`): streams a PNG with `StreamPeerGZIP`; checksums come
    from the engine's gzip. Rows are unfiltered: files were 28 % smaller to 18 % larger than before
    in our samples. Opaque images are now saved without an alpha channel. Feed the compressor
    exact 1 MiB pieces: `StreamPeerGZIP.finish()` fails if the rest doesn't fit its buffer.
  - `render()` still returns one `Image` and keeps the old limits (`is_image_size()`). The export
    dialog starts at a scale within them and notes when an image is larger, because many
    programs can't open such files.
  - The separate "writing" phase is gone: `ProgressDialog.show_busy()` and
    `MapImageRenderer.is_writing()` were removed. `JobProgress.finish()` rules out a late cancel.
  - Checked with a separate decoder (Python zlib) up to 427 megapixels, which took 40 s.
- [ ] Step 3d manual check (Windows): export a large map above 16384 px and open it in an image
  viewer; cancel one.
- [x] Fix: the layer panel overlapped the status bar (worst on wide windows), 382 tests green.
  The right column is now anchored above the status bar like the terrain palette
  (`Main._fit_side_panels()`); the layer list takes the remaining height, scrolls, and scrolls
  to the active layer when that changes.
- [x] Fix: the status bar was wider than the default window, cutting text off at both ends, 383
  tests green. Smaller text and spacing; the layer field takes the remaining room and is
  shortened with "…" (full text in the tooltip), with its hidden/locked flag before the name.
- [x] Step 4: rectangular flat-top maps (even-q), 396 tests green
  - `HexCoordinates.OffsetType` (EVEN_R / EVEN_Q); each `HexGrid` has one, and layers, selection,
    fill, rendering, generation, export and the status bar convert through it. New maps get the
    type that fits their orientation (`HexLayout.offset_type_for()`).
  - File format 5: `map.offset`. Older files are even-r, so existing flat-top maps open exactly
    as saved (slanted); nothing is moved or dropped.
  - The generator places its noise by the real hex positions of even-q maps. Even-r maps
    generate and export exactly as before (compared with the previous version).
  - The low-detail shader was compared with the map at every hex centre on a real renderer.
- [ ] Step 4 manual check (Windows): new flat-top map: paint, fill, drag-select, generate, zoom
  out, export, save and reopen; open an old flat-top map.
- [x] Step 5: autosave and crash recovery, 412 tests green
  - `Autosave` (ui) writes a recovery copy to `user://autosave/` every 30 s if the map has changed
    since the last one. It works on a thread from `MapData.snapshot()`; the project file is never
    touched. Saving, replacing the map or quitting normally deletes the copy.
  - `RecoveryStore` (tools): one copy per running editor plus a small info file, rewritten every
    2 s. A copy whose info file is over 10 s old was left by a crash; copies of other open
    editors are not offered.
  - `RecoveryDialog` at the next start (or File → Recover Unsaved Maps…): Recover, Delete…,
    Not now. A recovered map opens as unsaved changes of its project file, or untitled if that
    file was saved again later.
  - Checked in a real window: a killed editor's generated 1000 × 1000 map came back identical;
    worst frame while autosaving 31 ms.
- [ ] Step 5 manual check (Windows): edit, wait 30 s, end the app in Task Manager, start it again
  and recover; also Not now, Delete…, and a normal quit (nothing offered afterwards).
- [x] Keyboard zoom, 415 tests green: Ctrl++ / Ctrl+- (main keys and numpad; Ctrl+= too, so Shift
  isn't needed) zoom about the view centre by one wheel notch; holding the keys repeats.
- [x] Step 6: Windows build, version 1.0.0 (`config/version` in `project.godot`)
  - `tools/build_windows.sh` makes `export/Hexmer-<version>-windows.zip` (git-ignored): one
    `Hexmer.exe` with the data inside, the license, and the notices of Godot and its libraries.
  - It exports a clean copy without git-ignored files and fails if an unexpected file is packed.
    Exporting from the Godot editor would also pack PNGs lying in the project folder.
  - Checked on Windows 10 with a self-checking build of the same code, in a folder with a space
    and accents: terrains, sprites, biomes, `maps/` next to the app, autosave, save / open,
    sprite pack import, PNG export, zoomed-out drawing.
- [ ] Step 6 manual check (Windows): unzip `export/Hexmer-1.0.0-windows.zip`, start the app and use
  it as usual (menus, file dialogs, paint, generate, export, quit).

## Known issues
- The Windows app isn't signed, so SmartScreen may warn about an unknown publisher.
- Autosave: up to 30 s of work is lost in a crash. Restarting within 10 s of a crash, the offer
  appears only after about 11 s. Stopping the app with the Godot editor's Stop button counts as a crash.
- Annotations can't be dragged to
  another hex; delete and re-add instead. The Label tool on a hidden/locked active layer does
  nothing (same hint as painting: the status bar flag).
- Objects always draw above every terrain hex, whatever their layer order. Forests from the
  generator are still hex-filling terrain (not trees as objects).
- The palette is a flat list in registry order; categories show only in tooltips.
- Sprite packs: remembered (library) packs apply to every map, so their re-skins also show on
  maps that don't list them; a pack loaded only by an opened map stays loaded for the session
  (remove it in Sprite Packs… to unload it). Pack subfolders are not read. The palette is a flat
  list (categories only in tooltips).
- Closing the app while a large map is generating can wait up to about a second for the
  running generator pass.
- The generation preview ignores the half-hex shift of rows (or columns) and draws hexes as square
  pixels stretched to the map's aspect ratio.
- "Keep edits" relies on regenerating the previous generation: after a generator change in a
  later app version, or with a different terrain/biome library, every changed hex counts as
  a manual edit and is kept (nothing is lost, but less gets regenerated). Generating only
  inside a selection is not supported yet.
- PNG export of very large images takes minutes (in the background; about 0.1 s per megapixel).
  Images above 65536 px per side or 4295 megapixels are refused.
- Undoing back to the saved state still counts as unsaved (dirty is not tied to the undo
  stack). Undo history is cleared when a map is opened or created.
- Map settings panel limits are 1–1000 hexes and 4–256 px; files may hold larger values
  (up to 4096), which the panel then shows clamped.
- Terrain folders loaded for an opened map stay in the palette for later maps.
- Flat-top maps saved before file format 5 stay slanted (even-r); there is no conversion.
- Touchpad pinch/pan gestures (`InputEventMagnifyGesture` / `InputEventPanGesture`) are not
  handled yet; touchpad scrolling works as wheel zoom.
- Dragging across a panel pauses the stroke; re-entering the map joins the two points with
  a line, which can paint hexes hidden under the panel.
- Hover does not show the hex's terrain in the status bar yet.
- Undo/redo of a paint stroke still applies to a layer locked afterwards (lock only blocks
  new edits).
- Painting on a hidden or locked layer silently does nothing; the only hint is the status
  bar's "(hidden)" / "(locked)" flag before the layer name.
- The grid overlay is not a row in the layer panel (spec lists it as a layer); it is always shown.
- Layers can only be reordered with Up/Down; no drag-and-drop yet.
- No "select all" or "invert selection" yet.
- Zoomed out (low detail), objects are not drawn and terrain shows flat colours. Each
  visible layer keeps a full-map texture on the GPU (4 bytes per hex: 4 MB per layer at
  1000 × 1000), empty layers included.
- GDScript consts can't use `PackedStringArray(...)` constructors; use typed `Array[String]`.
- The layout enum is `HexLayout.HexOrientation`; plain `Orientation` clashes with Godot's
  global `Orientation` enum.
