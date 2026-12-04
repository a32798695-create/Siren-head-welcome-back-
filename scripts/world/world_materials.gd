class_name WorldMaterials
extends RefCounted
## Shared procedural textures and materials of the world module.
##
## Everything is created on first use and cached in static variables for the
## lifetime of the game, so the menu backdrop and the forest reuse the same GPU
## resources and already-compiled shaders. Textures are small seamless noise
## images generated natively (FastNoiseLite) and coloured in the shaders.

## Render layer bit of outdoor geometry (terrain, trees, undergrowth, fog).
## Interior house lights exclude it so they never shine through walls.
const OUTDOOR_LAYER := 1 << 10

const TERRAIN_SHADER := preload("res://shaders/world/terrain.gdshader")
const TREE_NEAR_SHADER := preload("res://shaders/world/tree_near.gdshader")
const TREE_FAR_SHADER := preload("res://shaders/world/tree_far.gdshader")
const FOLIAGE_SHADER := preload("res://shaders/world/foliage.gdshader")
const ROCK_SHADER := preload("res://shaders/world/rock.gdshader")
const STRUCTURE_SHADER := preload("res://shaders/world/structure.gdshader")
const SKY_SHADER := preload("res://shaders/world/night_sky.gdshader")
const GROUND_FOG_SHADER := preload("res://shaders/world/ground_fog.gdshader")

const TEXTURE_SIZE := 256

static var _cache: Dictionary[StringName, Resource] = {}


# --- Textures ------------------------------------------------------------------

## General purpose fractal noise (≈8 features per tile).
static func detail_noise() -> Texture2D:
	if not _cache.has(&"tex_detail"):
		_cache[&"tex_detail"] = _make_noise_texture(_detail_image())
	return _cache[&"tex_detail"]


## Cellular distance noise (stones, plates, specks).
static func cell_noise() -> Texture2D:
	if not _cache.has(&"tex_cells"):
		var noise := FastNoiseLite.new()
		noise.seed = 4127
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.frequency = 1.0 / 22.0
		noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
		noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		_cache[&"tex_cells"] = _make_noise_texture(noise.get_seamless_image(TEXTURE_SIZE, TEXTURE_SIZE, false, false, 0.1, true))
	return _cache[&"tex_cells"]


## Tangent-space normal map derived from detail_noise().
static func normal_noise() -> Texture2D:
	if not _cache.has(&"tex_normal"):
		var img := _detail_image()
		img.bump_map_to_normal_map(6.0)
		_cache[&"tex_normal"] = _make_noise_texture(img)
	return _cache[&"tex_normal"]


## Soft low-frequency noise for clouds and fog sheets.
static func soft_noise() -> Texture2D:
	if not _cache.has(&"tex_soft"):
		var noise := FastNoiseLite.new()
		noise.seed = 913
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 1.0 / 60.0
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = 4
		noise.fractal_gain = 0.5
		_cache[&"tex_soft"] = _make_noise_texture(noise.get_seamless_image(TEXTURE_SIZE, TEXTURE_SIZE, false, false, 0.15, true))
	return _cache[&"tex_soft"]


# --- Materials -----------------------------------------------------------------

static func terrain() -> ShaderMaterial:
	return _shader_material(&"terrain", TERRAIN_SHADER)


## Trees, saplings, logs and stumps near the camera (needle fringe).
static func tree_near() -> ShaderMaterial:
	return _shader_material(&"tree_near", TREE_NEAR_SHADER)


## Distant trees (no alpha testing).
static func tree_far() -> ShaderMaterial:
	return _shader_material(&"tree_far", TREE_FAR_SHADER)


static func foliage() -> ShaderMaterial:
	return _shader_material(&"foliage", FOLIAGE_SHADER)


static func rock() -> ShaderMaterial:
	return _shader_material(&"rock", ROCK_SHADER)


## Houses (grime and moss near the ground).
static func structure_house() -> ShaderMaterial:
	return _shader_material(&"structure_house", STRUCTURE_SHADER)


## Free-standing props (no ground-relative grime: their meshes are merged).
static func structure_props() -> ShaderMaterial:
	if not _cache.has(&"structure_props"):
		var mat := _shader_material(&"structure_props", STRUCTURE_SHADER)
		mat.set_shader_parameter(&"grime_height", 0.0)
	return _cache[&"structure_props"]


static func sky() -> ShaderMaterial:
	if not _cache.has(&"sky"):
		var mat := ShaderMaterial.new()
		mat.shader = SKY_SHADER
		mat.set_shader_parameter(&"cloud_noise", soft_noise())
		_cache[&"sky"] = mat
	return _cache[&"sky"]


## A new material for one ground-fog sheet (each sheet has its own height/alpha).
static func new_ground_fog() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = GROUND_FOG_SHADER
	mat.set_shader_parameter(&"fog_noise", soft_noise())
	return mat


## Drifting dust / needle motes (High and Ultra).
static func dust() -> StandardMaterial3D:
	if not _cache.has(&"dust"):
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = Color(0.75, 0.75, 0.72, 0.55)
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 1))
		grad.set_color(1, Color(1, 1, 1, 0))
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 32
		tex.height = 32
		mat.albedo_texture = tex
		_cache[&"dust"] = mat
	return _cache[&"dust"]


## Base material of a bare light bulb; FlickerLight duplicates it per bulb.
static func bulb() -> StandardMaterial3D:
	if not _cache.has(&"bulb"):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.92, 0.75)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.7, 0.38)
		mat.emission_energy_multiplier = 12.0
		mat.roughness = 0.2
		_cache[&"bulb"] = mat
	return _cache[&"bulb"]


# --- Internals -----------------------------------------------------------------

static func _detail_image() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = 1733
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 1.0 / 32.0
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.52
	return noise.get_seamless_image(TEXTURE_SIZE, TEXTURE_SIZE, false, false, 0.1, true)


static func _make_noise_texture(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _shader_material(key: StringName, shader: Shader) -> ShaderMaterial:
	if not _cache.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter(&"noise_detail", detail_noise())
		mat.set_shader_parameter(&"noise_cells", cell_noise())
		mat.set_shader_parameter(&"noise_normal", normal_noise())
		_cache[key] = mat
	return _cache[key]
