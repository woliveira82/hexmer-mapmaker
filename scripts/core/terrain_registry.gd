class_name TerrainRegistry
## Resolves terrain IDs to [TerrainDefinition]s. Unknown IDs resolve to null so callers can
## keep the cell's logical data and draw a placeholder.

const STARTER_TERRAIN_DIR: String = "res://resources/terrain"

var _definitions: Dictionary[StringName, TerrainDefinition] = {}
var _order: Array[StringName] = []


## Adds [param definition]. Returns false (and adds nothing) if its ID is empty or taken.
func register(definition: TerrainDefinition) -> bool:
	if definition == null or definition.id.is_empty() or _definitions.has(definition.id):
		return false
	_definitions[definition.id] = definition
	_order.append(definition.id)
	return true


## Replaces the registered definition with [param definition]'s ID, keeping its palette
## position; registers it if the ID is new. Returns false if the ID is empty.
func replace(definition: TerrainDefinition) -> bool:
	if definition == null or definition.id.is_empty():
		return false
	if not _definitions.has(definition.id):
		return register(definition)
	_definitions[definition.id] = definition
	return true


## Outcome of [method apply_pack]: the terrain IDs added and the ones re-skinned.
class PackChanges:
	extends RefCounted
	var added: Array[StringName] = []
	var reskinned: Array[StringName] = []


## Applies a loaded [param pack]: terrains with new IDs are added (category "Imported" and a
## colour from their first sprite unless the manifest says otherwise); terrains with
## existing IDs are re-skinned: the pack's sprites (if any) and the manifest fields it sets
## replace the existing ones, the rest is kept. The ID stays, so maps and the generator use
## the new art. Existing definitions are copied, never modified (they may be shared
## resources). Applying packs in order means later packs win.
func apply_pack(pack: SpritePack) -> PackChanges:
	var changes := PackChanges.new()
	if pack == null or not pack.ok():
		return changes
	for entry: SpritePack.Entry in pack.entries:
		var existing: TerrainDefinition = get_definition(entry.id)
		var definition: TerrainDefinition
		if existing != null:
			definition = existing.duplicate() as TerrainDefinition
		else:
			if entry.variants.is_empty() and not entry.has_color:
				var warning: String = "Terrain \"%s\" has no sprites or colour; skipped." % entry.id
				if not pack.warnings.has(warning):
					pack.warnings.append(warning)
				continue
			definition = TerrainDefinition.new()
			definition.id = entry.id
			definition.display_name = SpritePack.humanize(entry.id)
			definition.category = SpritePack.DEFAULT_CATEGORY
		if not entry.display_name.is_empty():
			definition.display_name = entry.display_name
		if not entry.category.is_empty():
			definition.category = entry.category
		if entry.has_color or existing == null:
			definition.color = entry.color
		if not entry.variants.is_empty():
			definition.variants = entry.variants.duplicate()
		for property: String in entry.placement:
			definition.set(property, entry.placement[property])
		replace(definition)
		if existing != null:
			changes.reskinned.append(entry.id)
		else:
			changes.added.append(entry.id)
	return changes


## Removes every definition (e.g. before rebuilding the library).
func clear() -> void:
	_definitions.clear()
	_order.clear()


## Returns the definition for [param id], or null if it is not registered.
func get_definition(id: StringName) -> TerrainDefinition:
	return _definitions.get(id)


## Returns true if [param id] is registered.
func has(id: StringName) -> bool:
	return _definitions.has(id)


## Returns all registered IDs in registration order.
func ids() -> Array[StringName]:
	return _order.duplicate()


## Returns the distinct categories in registration order.
func categories() -> PackedStringArray:
	var result := PackedStringArray()
	for id: StringName in _order:
		var category: String = _definitions[id].category
		if not result.has(category):
			result.append(category)
	return result


## Returns the IDs in [param category], in registration order.
func ids_in_category(category: String) -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in _order:
		if _definitions[id].category == category:
			result.append(id)
	return result


## Registers every [TerrainDefinition] .tres file in [param dir_path], sorted by file name.
## Returns the number added. Files that fail to load or have duplicate IDs are skipped
## with a warning.
func load_directory(dir_path: String) -> int:
	var files: PackedStringArray = ResourceLoader.list_directory(dir_path)
	files.sort()
	var added: int = 0
	for file: String in files:
		if not file.ends_with(".tres"):
			continue
		var path: String = dir_path.path_join(file)
		var definition := ResourceLoader.load(path) as TerrainDefinition
		if definition == null:
			push_warning("Not a TerrainDefinition: %s" % path)
		elif not register(definition):
			push_warning("Skipped terrain with empty or duplicate ID: %s" % path)
		else:
			added += 1
	return added


## Returns a registry loaded with the starter terrains.
static func create_starter() -> TerrainRegistry:
	var registry := TerrainRegistry.new()
	registry.load_directory(STARTER_TERRAIN_DIR)
	return registry
