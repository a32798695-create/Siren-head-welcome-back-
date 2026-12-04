class_name MenuBackdrop
extends Node3D
## Main-menu backdrop (docs §8.2): a small, dense, misty pine clearing with its
## own sky, moon, fog and ground-fog sheets, generated in a few hundred ms.
##
## The camera stands at the edge of the clearing at eye height, pitched up a
## little into the trees. The Siren Head spot is SIREN_DISTANCE m away, a bit
## to the right of the view axis (right half of the frame), with a lane kept
## free of trunks so the whole figure and its sirens read. Behind it the
## forest opens into a small glade where the low moon backlights the fog,
## giving a bright rim/halo behind the silhouette.

const SEED := 90217
const REGION_HALF := 70.0
const EYE_HEIGHT := 1.65
const SIREN_DISTANCE := 15.0
## Degrees to the right of the camera's view axis.
const SIREN_BEARING := 20.0
const CAMERA_PITCH := 9.0
const FOG_END := 72.0

var _road: WorldRoad
var _hf: WorldHeightfield
var _mask: WorldPlacementMask
var _forest: WorldForest
var _undergrowth: WorldUndergrowth
var _atmosphere: WorldAtmosphere
var _fog_layers: WorldFogLayers
var _camera_xform := Transform3D.IDENTITY
var _siren_xform := Transform3D.IDENTITY


func _ready() -> void:
	_generate()
	_apply_graphics(Settings.get_graphics_config())
	Events.graphics_settings_changed.connect(_on_graphics_settings_changed)


## Menu camera: eye height, looking into the forest.
func get_camera_transform() -> Transform3D:
	return _camera_xform


## Where Siren Head stands: on the ground ~15 m in front of the camera, its
## -Z facing the camera.
func get_siren_head_transform() -> Transform3D:
	return _siren_xform


func _generate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	_road = WorldRoad.new()
	_road.generate(rng, WorldHeightfield.HALF_EXTENT)
	_hf = WorldHeightfield.new()
	_hf.setup(SEED, _road)
	_road.set_heights(Callable(_hf, "natural_height"))
	_hf.generate()
	_mask = WorldPlacementMask.new(WorldHeightfield.HALF_EXTENT)

	# Stand 80 m from the road, looking away from it into the trees.
	var cam_x := rng.randf_range(-20.0, 20.0)
	var road_z := _road.z_at(cam_x)
	var cam := Vector3(cam_x, 0.0, road_z + 80.0)
	var forward := Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, rng.randf_range(-0.25, 0.25))
	var right := forward.cross(Vector3.UP)
	var to_siren := (forward * cos(deg_to_rad(SIREN_BEARING)) + right * sin(deg_to_rad(SIREN_BEARING))).normalized()
	var siren := cam + to_siren * SIREN_DISTANCE
	var glade := siren + to_siren * 13.0

	# Level the clearing gently so the figure stands at about the camera's level.
	var ground := (_hf.get_height(cam.x, cam.z) + _hf.get_height(siren.x, siren.z)) * 0.5
	var mid := (cam + siren) * 0.5
	var yaw := Basis.looking_at(to_siren, Vector3.UP).get_euler().y
	_hf.flatten_rect(Vector2(mid.x, mid.z), Vector2(6.0, SIREN_DISTANCE * 0.5 + 4.0), yaw, ground, 9.0, 0.25)
	_hf.disturb_circle(Vector2(cam.x, cam.z), 5.0, 0.3)
	cam.y = _hf.get_height(cam.x, cam.z)
	siren.y = _hf.get_height(siren.x, siren.z)

	# Keep the view lane, the clearing and the glade free of trunks.
	_mask.mark_circle(Vector2(cam.x, cam.z), 7.5, WorldPlacementMask.CLEARING)
	_mask.mark_circle(Vector2(cam.x, cam.z), 1.5, WorldPlacementMask.CORE)
	_mask.mark_segment(Vector2(cam.x, cam.z), Vector2(siren.x, siren.z), 3.2, WorldPlacementMask.CLEARING)
	_mask.mark_circle(Vector2(siren.x, siren.z), 4.5, WorldPlacementMask.CLEARING)
	_mask.mark_circle(Vector2(siren.x, siren.z), 1.6, WorldPlacementMask.CORE)
	_mask.mark_circle(Vector2(glade.x, glade.z), 8.0, WorldPlacementMask.CLEARING)
	_hf.finalize()

	_camera_xform = Transform3D(Basis.looking_at(forward * cos(deg_to_rad(CAMERA_PITCH)) + Vector3.UP * sin(deg_to_rad(CAMERA_PITCH)), Vector3.UP),
			cam + Vector3.UP * EYE_HEIGHT)
	_siren_xform = Transform3D(Basis.looking_at(-to_siren, Vector3.UP), siren)

	var center := Vector2(cam.x, cam.z) + Vector2(forward.x, forward.z) * (REGION_HALF * 0.5)
	var region := Rect2(center - Vector2.ONE * REGION_HALF, Vector2.ONE * REGION_HALF * 2.0)
	var terrain := WorldTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(_hf, region, false)

	_forest = WorldForest.new()
	_forest.name = "Forest"
	add_child(_forest)
	_forest.scatter(_hf, _mask, region, SEED + 3, INF, 1.2)
	_forest.build_visuals(true)

	var near_region := Rect2(Vector2(cam.x, cam.z) - Vector2(40.0, 40.0), Vector2(80.0, 80.0))
	_undergrowth = WorldUndergrowth.new()
	_undergrowth.name = "Undergrowth"
	add_child(_undergrowth)
	_undergrowth.build(_hf, _mask, near_region, Rect2(), SEED + 5)

	# Low moon just right of and behind the figure: a backlit halo in the fog.
	var to_moon := to_siren.rotated(Vector3.UP, -deg_to_rad(7.0))
	_atmosphere = WorldAtmosphere.new()
	_atmosphere.name = "Atmosphere"
	add_child(_atmosphere)
	_atmosphere.setup(rad_to_deg(atan2(to_moon.x, -to_moon.z)), 17.0)
	_atmosphere.set_fog_end_override(FOG_END)

	_fog_layers = WorldFogLayers.new()
	_fog_layers.name = "GroundFog"
	add_child(_fog_layers)
	var half := WorldHeightfield.HALF_EXTENT
	var step := WorldHeightfield.SPACING
	_fog_layers.setup(_hf.build_height_texture(), Rect2(-half - step * 0.5, -half - step * 0.5, half * 2.0 + step, half * 2.0 + step),
			_mask.build_fog_texture(), _mask.get_rect())
	_fog_layers.set_fixed_center(Vector2(cam.x, cam.z) + Vector2(forward.x, forward.z) * 24.0)


func _on_graphics_settings_changed(config: Dictionary) -> void:
	_apply_graphics(config)


func _apply_graphics(config: Dictionary) -> void:
	_atmosphere.apply_graphics(config)
	_fog_layers.apply_graphics(config)
	_forest.apply_graphics(config)
	_undergrowth.apply_graphics(config)
