class_name ModelTextures
extends RefCounted
## Process-wide cache of the procedural noise textures used by the Models
## module's shaders.
##
## Each texture is a seamless grayscale noise image (coloured by the shaders) or
## a normal map derived from noise. Images are generated on
## [WorkerThreadPool] threads; until an image is ready its [ImageTexture]
## holds a tiny neutral placeholder, so requesting textures never stalls the
## main thread. Every material and every model instance shares the same
## textures, so a menu Siren Head and an in-game one generate nothing twice.

## Fine fBm detail (fibres, grain, mottling). 512².
const FINE := &"fine"
## Large soft blotches (stains, rust, grime). 256².
const BLOTCH := &"blotch"
## Cellular crack/scale pattern (dried skin, worn paint). 256².
const CELLS := &"cells"
## Wrinkled, fibrous normal map for flesh and leather. 512².
const FLESH_NORMAL := &"flesh_normal"
## Subtle dented/pitted normal map for metal and plastic. 256².
const METAL_NORMAL := &"metal_normal"
## Soft cloth-fold normal map. 256².
const CLOTH_NORMAL := &"cloth_normal"

const _ALL: Array[StringName] = [FINE, BLOTCH, CELLS, FLESH_NORMAL, METAL_NORMAL, CLOTH_NORMAL]

## Texture id -> WorkerThreadPool task id of the images still generating.
static var _tasks: Dictionary = {}


## Returns the shared texture [param id] (one of the constants above).
static func get_texture(id: StringName) -> Texture2D:
	var key := StringName("tex_" + id)
	var tex: Texture2D = ModelCache.fetch(key)
	if tex == null:
		tex = _create(id)
		ModelCache.store(key, tex)
	return tex


## Number of textures still generating on worker threads.
static func pending_count() -> int:
	return _tasks.size()


## Requests every texture so that generation starts as early as possible.
static func warm_up() -> void:
	for id in _ALL:
		get_texture(id)


static func _create(id: StringName) -> Texture2D:
	match id:
		FINE:
			return _spawn(id, 512, _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.018, 6, 2.1, 0.55, 1101), 0.0)
		BLOTCH:
			return _spawn(id, 256, _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 4, 2.0, 0.5, 2202), 0.0)
		CELLS:
			var cells := _noise(FastNoiseLite.TYPE_CELLULAR, 0.03, 2, 2.0, 0.35, 3303)
			cells.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
			cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			return _spawn(id, 256, cells, 0.0)
		FLESH_NORMAL:
			var fn := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.022, 5, 2.3, 0.6, 4404)
			fn.fractal_type = FastNoiseLite.FRACTAL_RIDGED
			return _spawn(id, 512, fn, 9.0)
		METAL_NORMAL:
			return _spawn(id, 256, _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03, 4, 2.0, 0.45, 5505), 3.0)
		CLOTH_NORMAL:
			var cn := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02, 3, 2.4, 0.4, 6606)
			cn.fractal_type = FastNoiseLite.FRACTAL_RIDGED
			return _spawn(id, 256, cn, 5.0)
	push_error("ModelTextures: unknown texture id %s" % id)
	return null


static func _noise(type: FastNoiseLite.NoiseType, frequency: float, octaves: int,
		lacunarity: float, gain: float, noise_seed: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.fractal_lacunarity = lacunarity
	n.fractal_gain = gain
	n.seed = noise_seed
	return n


## Creates the texture with a neutral placeholder and queues the real image on
## a worker thread. [param bump] > 0 turns the noise into a normal map.
static func _spawn(id: StringName, size: int, noise: FastNoiseLite, bump: float) -> ImageTexture:
	var placeholder: Image
	if bump > 0.0:
		placeholder = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		placeholder.fill(Color(0.5, 0.5, 1.0))
	else:
		placeholder = Image.create_empty(4, 4, false, Image.FORMAT_L8)
		placeholder.fill(Color(0.5, 0.5, 0.5))
	var tex := ImageTexture.create_from_image(placeholder)
	_tasks[id] = WorkerThreadPool.add_task(ModelTextures._generate.bind(id, size, noise, bump), true,
			"ModelTextures")
	return tex


## Worker thread: renders the noise image, then hands it to the main thread.
static func _generate(id: StringName, size: int, noise: FastNoiseLite, bump: float) -> void:
	var img := noise.get_seamless_image(size, size, false, false, 0.15, true)
	if bump > 0.0:
		img.bump_map_to_normal_map(bump)
	img.generate_mipmaps()
	ModelTextures._finish.call_deferred(id, img)


## Main thread: releases the finished task and uploads its image.
static func _finish(id: StringName, img: Image) -> void:
	if _tasks.has(id):
		WorkerThreadPool.wait_for_task_completion(_tasks[id])
		_tasks.erase(id)
	var tex: ImageTexture = ModelCache.fetch(StringName("tex_" + id))
	if tex != null:
		tex.set_image(img)
