class_name ModelCache
extends RefCounted
## Process-wide store for the Models module's generated resources (meshes,
## skins, materials, textures).
##
## Items survive scene changes (a Siren Head built for the main menu is reused
## by the game scene) and are released when the scene tree's root leaves the
## tree at shutdown, i.e. while the rendering server still exists.

static var _store: Dictionary = {}
static var _hooked := false


## Returns the cached item [param key] or null.
static func fetch(key: StringName) -> Variant:
	return _store.get(key)


## Stores [param value] under [param key].
static func store(key: StringName, value: Variant) -> void:
	_store[key] = value
	if _hooked:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		_hooked = true
		tree.root.tree_exiting.connect(ModelCache.release, CONNECT_ONE_SHOT)


## Drops every cached item.
static func release() -> void:
	_store.clear()
	_hooked = false
