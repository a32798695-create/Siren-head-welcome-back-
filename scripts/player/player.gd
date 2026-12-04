class_name Player
extends CharacterBody3D
## The first-person survivor (scenes/player/player.tscn, group "player").
##
## Movement (walk 3.2 / sprint 6.2 m/s, small-step climbing), mouse / gamepad /
## touch look, head bob with distance-based footsteps and noise, trauma camera
## shake, a lagging warm flashlight that flickers under threat, the survival
## rules of docs/ARCHITECTURE.md §9.2 (hunger, health, stamina), a 4-slot food
## inventory with the first-person eating animation (M1 FPArms), interaction
## with anything in group "interactable", the Siren Head kill sequence and the
## starvation collapse.

## Short HUD notice requested by the player ("You have no food", ...).
signal message_requested(text: String)

const MAX_HUNGER := 100.0
const MAX_HEALTH := 100.0
const MAX_STAMINA := 100.0
const START_HUNGER := 50.0

# --- Survival rules (§9.2) -----------------------------------------------------
const HUNGER_DRAIN := 0.1                 # per second: 1 point per 10 s
const SPRINT_HUNGER_FACTOR := 1.2         # 20 % faster while sprinting
const STARVE_DAMAGE := 12.0               # health per second at 0 hunger
const HEALTH_REGEN := 2.0                 # health per second while fed
const SPRINT_STAMINA_DRAIN := 16.0
const STAMINA_REGEN := 12.0
const STAMINA_REGEN_DELAY := 1.0
const EXHAUSTED_UNLOCK := 25.0
const WALK_SPEED := 3.2
const SPRINT_SPEED := 6.2
const EAT_SPEED_FACTOR := 0.5
const EAT_DURATION := 2.6
const INVENTORY_SLOTS := 4
const NOISE_WALK := 0.15
const NOISE_SPRINT := 0.6
const NOISE_EAT := 0.2
## Eating is refused when less hunger than this is missing.
const MIN_EAT_DEFICIT := 3.0

# --- Body and camera ------------------------------------------------------------
const EYE_HEIGHT := 1.65
const BASE_FOV := 75.0
const PITCH_LIMIT := deg_to_rad(85.0)
const GROUND_ACCEL := 14.0
const GROUND_DECEL := 16.0
const AIR_ACCEL := 2.5
const MAX_FALL_SPEED := 45.0
const STEP_HEIGHT := 0.36
const LAND_IMPACT_SPEED := 5.5
const MOUSE_SENSITIVITY := 0.0022         # radians per pixel at sensitivity 1
const GAMEPAD_LOOK_SPEED := 2.8           # radians per second at full deflection
const WALK_STRIDE := 0.78                 # metres per footstep
const SPRINT_STRIDE := 1.15
const BOB_VERTICAL := 0.034
const BOB_LATERAL := 0.022
const TRAUMA_DECAY := 1.3
const SHAKE_MAX_ROTATION := Vector3(2.6, 2.2, 3.4)   # degrees: pitch, yaw, roll
const SHAKE_MAX_OFFSET := 0.055
const KILL_TURN_RATE := 9.0
const KILL_LIFT := 0.85
const COLLAPSE_TIME := 2.4

# --- Flashlight -------------------------------------------------------------------
const FLASHLIGHT_ENERGY := 2.4
const FLASHLIGHT_LAG := 13.0
const FLICKER_THREAT := 0.55

const FP_ARMS_SCENE := "res://scenes/models/fp_arms.tscn"

var hunger: float = START_HUNGER
var health: float = MAX_HEALTH
var stamina: float = MAX_STAMINA

@onready var _head: Node3D = $Head
@onready var _rig: Node3D = $Head/CameraRig
@onready var _camera: Camera3D = $Head/CameraRig/Camera3D
@onready var _flash_pivot: Node3D = $Head/CameraRig/Camera3D/FlashlightPivot
@onready var _flashlight: SpotLight3D = $Head/CameraRig/Camera3D/FlashlightPivot/Flashlight
@onready var _ray: RayCast3D = $Head/CameraRig/Camera3D/InteractRay

var _arms = null
var _gravity: float = 9.8
var _yaw: float = 0.0
var _pitch: float = 0.0
var _control_enabled: bool = true
var _alive: bool = true
var _sprinting: bool = false
var _exhausted: bool = false
var _since_sprint: float = 10.0
var _house_id: int = -1
var _bounds: Rect2 = Rect2()
var _last_floor_position: Vector3 = Vector3.ZERO

var _inventory: Array[StringName] = []
var _eating: bool = false
var _eating_food: StringName = &""
var _eat_time: float = 0.0
var _bites: int = 0

var _interact_target: Node = null
var _target_usable: bool = false
var _last_prompt: String = ""
var _using_gamepad: bool = false

var _bob_phase: float = 0.0
var _bob_weight: float = 0.0
var _land_dip: float = 0.0
var _land_velocity: float = 0.0
var _trauma: float = 0.0
var _trauma_decay: float = TRAUMA_DECAY
var _shake_time: float = 0.0
var _shake_noise: FastNoiseLite = FastNoiseLite.new()

var _flashlight_on: bool = true
var _flash_basis: Quaternion = Quaternion.IDENTITY
var _threat: float = 0.0
var _flicker_timer: float = 2.0
var _flicker_left: float = 0.0
var _flicker_level: float = 1.0

var _in_kill: bool = false
var _killer = null
var _kill_time: float = 0.0
var _kill_lift: float = 0.0
var _collapse: float = 0.0
var _look_target: Vector3 = Vector3.ZERO
var _look_target_rate: float = 0.0
var _heartbeat_timer: float = 0.0
var _breath = null
var _breath_tween: Tween

var _sent_hunger: float = -1.0
var _sent_health: float = -1.0
var _sent_stamina: float = -1.0


func _ready() -> void:
	add_to_group("player")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_shake_noise.frequency = 1.0
	_ray.target_position = Vector3(0.0, 0.0, -2.6)
	_ray.add_exception(self)
	_flash_basis = _camera.global_basis.get_rotation_quaternion()
	_flashlight.light_energy = FLASHLIGHT_ENERGY
	_yaw = rotation.y
	_last_floor_position = global_position
	_load_arms()
	_breath = Audio.create_2d_emitter(&"breath_loop", self, false, -60.0)

	Events.camera_shake.connect(_on_camera_shake)
	Events.kill_sequence_started.connect(start_kill_sequence)
	Events.player_entered_house.connect(_on_entered_house)
	Events.player_exited_house.connect(_on_exited_house)
	Events.threat_level_changed.connect(_on_threat_level_changed)
	Events.siren_head_footstep.connect(_on_siren_head_footstep)
	Events.graphics_settings_changed.connect(_apply_graphics)
	Events.controls_settings_changed.connect(_on_controls_changed)
	Events.game_paused.connect(_on_game_paused)
	Events.gameplay_started.connect(_on_gameplay_started)
	Events.player_died.connect(_on_run_ended.unbind(1))
	Events.player_won.connect(_on_run_ended)
	_apply_graphics(Settings.get_graphics_config())
	_emit_vitals(true)
	Events.inventory_changed.emit(get_inventory())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and motion.device != InputEvent.DEVICE_ID_EMULATION:
			add_look_delta(motion.relative * MOUSE_SENSITIVITY * Settings.look_sensitivity)
	elif event is InputEventMouseButton and event.is_pressed():
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_set_gamepad_mode(false)
			_update_mouse_mode()
	elif event is InputEventKey:
		_set_gamepad_mode(false)
	elif event is InputEventJoypadButton:
		_set_gamepad_mode(true)
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.4:
		_set_gamepad_mode(true)


func _process(delta: float) -> void:
	if _control_enabled and _alive:
		_read_gamepad_look(delta)
		if Input.is_action_just_pressed("interact"):
			_try_interact()
		if Input.is_action_just_pressed("eat"):
			_on_eat_requested()
		if Input.is_action_just_pressed("flashlight"):
			set_flashlight(not _flashlight_on)
	if _in_kill:
		_update_kill(delta)
	elif _look_target_rate > 0.0:
		_turn_towards(_look_target, _look_target_rate, delta)
	_update_camera_rig(delta)
	_update_flashlight(delta)
	_update_heartbeat(delta)


func _physics_process(delta: float) -> void:
	_move(delta)
	_update_stamina(delta)
	_update_survival(delta)
	_update_eating(delta)
	_update_interaction()


# --- Public API (docs/ARCHITECTURE.md §9.1) ------------------------------------------------

func get_camera() -> Camera3D:
	return _camera


## World position of the eyes (without head bob / shake).
func get_eye_position() -> Vector3:
	return _head.global_position


## Unit vector the camera looks along.
func get_look_direction() -> Vector3:
	return -_camera.global_basis.z


func is_sprinting() -> bool:
	return _sprinting


func is_indoors() -> bool:
	return _house_id >= 0


func is_alive() -> bool:
	return _alive


func is_flashlight_on() -> bool:
	return _flashlight_on


## Enables / disables every player input (movement, look, actions).
func set_control_enabled(enabled: bool) -> void:
	_control_enabled = enabled
	if not enabled:
		_sprinting = false
	_update_mouse_mode()


func add_camera_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## Siren Head caught the player: input locks, the camera whips round to the
## killer's head, the body is lifted and shaken, static and the flashlight go
## haywire. The AI calls Game.trigger_death(&"siren_head") ~1.6 s later.
func start_kill_sequence(killer: Node3D) -> void:
	if _in_kill or not _alive or Game.state == Game.State.WON:
		return
	_in_kill = true
	_killer = killer
	_kill_time = 0.0
	set_control_enabled(false)
	_cancel_eating()
	_set_breathing(false)
	_clear_prompt()
	add_camera_trauma(0.9)
	Audio.set_proximity_static(1.0)
	Settings.vibrate(900, 1.0)


## Adds a food item to the inventory. False when all 4 slots are full.
func add_food(food_id: StringName) -> bool:
	if not FoodData.is_valid(food_id) or _inventory.size() >= INVENTORY_SLOTS:
		return false
	_inventory.append(food_id)
	Events.inventory_changed.emit(get_inventory())
	return true


## Eats the carried item that best fits the current hunger (biggest meal that
## is fully used, otherwise the smallest). Plays the FPArms eating animation
## with per-food sounds; hunger is restored when the food is swallowed.
func eat_best_food() -> bool:
	if not _alive or _in_kill or _eating or not _control_enabled or _inventory.is_empty():
		return false
	var deficit := MAX_HUNGER - hunger
	if deficit < MIN_EAT_DEFICIT:
		return false
	var index := FoodData.best_index_for(_inventory, deficit)
	if index < 0:
		return false
	var food_id: StringName = _inventory[index]
	_inventory.remove_at(index)
	Events.inventory_changed.emit(get_inventory())
	_start_eating(food_id)
	return true


# --- Gameplay-module API ------------------------------------------------------------------

## Carried food ids (copy).
func get_inventory() -> Array[StringName]:
	return _inventory.duplicate()


func is_inventory_full() -> bool:
	return _inventory.size() >= INVENTORY_SLOTS


func is_eating() -> bool:
	return _eating


## True while aimed at an interactable that can be used right now.
func has_usable_target() -> bool:
	return _interact_target != null and _target_usable


## Rotation-only eye transform at rest (no bob/shake): where the intro's
## stand-up animation has to end.
func get_eye_transform() -> Transform3D:
	return _head.global_transform


## Puts the player on its feet at `spawn` (origin on the ground, -Z = facing).
func place_at(spawn: Transform3D) -> void:
	global_position = spawn.origin + Vector3.UP * 0.02
	var forward := -spawn.basis.z
	forward.y = 0.0
	_yaw = atan2(-forward.x, -forward.z) if forward.length_squared() > 0.0001 else 0.0
	_pitch = 0.0
	velocity = Vector3.ZERO
	_bob_phase = 0.0
	_bob_weight = 0.0
	_trauma = 0.0
	_land_dip = 0.0
	_apply_look()
	_rig.transform = Transform3D.IDENTITY
	_last_floor_position = global_position
	_flash_basis = _camera.global_basis.get_rotation_quaternion()


## Mouse/touch look input in radians: x turns right, y looks down (before
## the invert-Y option).
func add_look_delta(delta_radians: Vector2) -> void:
	if not _control_enabled or not _alive:
		return
	_yaw -= delta_radians.x
	var pitch_delta := delta_radians.y if Settings.invert_y else -delta_radians.y
	_pitch = clampf(_pitch + pitch_delta, -PITCH_LIMIT, PITCH_LIMIT)
	_apply_look()


## Switches the flashlight (click sound unless silent) and tells the AI.
func set_flashlight(on: bool, silent: bool = false) -> void:
	if on == _flashlight_on:
		return
	_flashlight_on = on
	_flashlight.visible = on
	if not silent:
		Audio.play_2d(&"flashlight_click", -5.0, randf_range(0.95, 1.06))
	Events.flashlight_toggled.emit(on)


## While control is disabled, smoothly turns the view towards `point`
## (rate = 1/s responsiveness; 0 stops). Used by the rescue sequence.
func look_towards(point: Vector3, rate: float = 2.5) -> void:
	_look_target = point
	_look_target_rate = rate


# --- Movement -------------------------------------------------------------------------------

func _move(delta: float) -> void:
	var on_floor := is_on_floor()
	if on_floor:
		_last_floor_position = global_position
	else:
		velocity.y = maxf(velocity.y - _gravity * delta, -MAX_FALL_SPEED)

	var input := Vector2.ZERO
	if _control_enabled and _alive:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var amount := minf(input.length(), 1.0)
	var wish := global_basis * Vector3(input.x, 0.0, input.y)
	wish.y = 0.0
	var direction := wish.normalized() if wish.length_squared() > 0.0001 else Vector3.ZERO

	_sprinting = (_control_enabled and on_floor and not _eating and not _exhausted and stamina > 0.0
			and Input.is_action_pressed("sprint") and input.y < -0.25 and amount > 0.3)
	var speed := SPRINT_SPEED if _sprinting else WALK_SPEED
	if _eating:
		speed *= EAT_SPEED_FACTOR
	var target := direction * speed * amount
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var accel := AIR_ACCEL
	if on_floor:
		accel = GROUND_ACCEL if target.length() >= horizontal.length() else GROUND_DECEL
	horizontal = horizontal.move_toward(target, accel * speed * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	var fall_speed := -velocity.y
	if on_floor:
		_try_step_up(delta)
	move_and_slide()
	if not on_floor and is_on_floor() and fall_speed > LAND_IMPACT_SPEED:
		_on_landed(fall_speed)
	_keep_inside_world()
	_advance_bob(delta)


## Climbs porch steps and thresholds up to STEP_HEIGHT that the capsule
## would otherwise stop at.
func _try_step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if motion.length_squared() < 0.000001:
		return
	var hit := KinematicCollision3D.new()
	if not test_move(global_transform, motion, hit):
		return
	if absf(hit.get_normal().y) > 0.35:
		return
	var lift := Vector3.UP * STEP_HEIGHT
	if test_move(global_transform, lift):
		return
	var raised := global_transform.translated(lift)
	if test_move(raised, motion):
		return
	var down := KinematicCollision3D.new()
	if test_move(raised.translated(motion), -lift, down):
		var rise := STEP_HEIGHT - down.get_travel().length()
		if rise > 0.02:
			global_position.y += rise + 0.01


func _keep_inside_world() -> void:
	if _bounds.size == Vector2.ZERO:
		var world = get_tree().get_first_node_in_group("world")
		if world != null and world.has_method("get_play_bounds"):
			_bounds = world.get_play_bounds()
	if _bounds.size != Vector2.ZERO:
		global_position.x = clampf(global_position.x, _bounds.position.x, _bounds.end.x)
		global_position.z = clampf(global_position.z, _bounds.position.y, _bounds.end.y)
	if global_position.y < _last_floor_position.y - 60.0:
		global_position = _last_floor_position + Vector3.UP * 0.5
		velocity = Vector3.ZERO


func _on_landed(fall_speed: float) -> void:
	var strength := clampf((fall_speed - LAND_IMPACT_SPEED) / 10.0, 0.0, 1.0)
	_land_velocity = -1.2 - 2.5 * strength
	add_camera_trauma(0.12 + 0.45 * strength)
	_play_footstep(-2.0)
	Events.noise_emitted.emit(global_position, clampf(0.25 + strength * 0.5, 0.0, 1.0))
	if strength > 0.5:
		Settings.vibrate(120, strength)


func _advance_bob(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 0.35:
		var stride := SPRINT_STRIDE if _sprinting else WALK_STRIDE
		var previous := _bob_phase
		_bob_phase += speed * delta / stride * PI
		if floori(_bob_phase / PI) != floori(previous / PI):
			_on_step()
		_bob_weight = move_toward(_bob_weight, clampf(speed / WALK_SPEED, 0.0, 1.6), delta * 4.0)
	else:
		_bob_weight = move_toward(_bob_weight, 0.0, delta * 3.0)


func _on_step() -> void:
	_play_footstep(-3.5 if _sprinting else -11.0)
	Events.noise_emitted.emit(global_position, NOISE_SPRINT if _sprinting else NOISE_WALK)


func _play_footstep(volume_db: float) -> void:
	var sound := &"player_step_wood" if is_indoors() else &"player_step_dirt"
	Audio.play_2d(sound, volume_db, randf_range(0.88, 1.12))


# --- Look & camera ---------------------------------------------------------------------------

func _apply_look() -> void:
	rotation.y = _yaw
	_head.rotation.x = _pitch


func _read_gamepad_look(delta: float) -> void:
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if stick.length_squared() < 0.0001:
		return
	# Squared response: precise aiming near the centre, fast turns at the rim.
	var curved := stick * stick.length()
	add_look_delta(curved * GAMEPAD_LOOK_SPEED * Settings.look_sensitivity * delta)


func _turn_towards(point: Vector3, rate: float, delta: float) -> void:
	var to := point - _head.global_position
	if to.length_squared() < 0.01:
		return
	var desired_yaw := atan2(-to.x, -to.z)
	var desired_pitch := clampf(atan2(to.y, Vector2(to.x, to.z).length()), -PITCH_LIMIT, PITCH_LIMIT)
	var t := 1.0 - exp(-rate * delta)
	_yaw = lerp_angle(_yaw, desired_yaw, t)
	_pitch = lerpf(_pitch, desired_pitch, t)
	_apply_look()


func _update_camera_rig(delta: float) -> void:
	_trauma = maxf(0.0, _trauma - _trauma_decay * delta)
	if _trauma <= 0.0:
		_trauma_decay = TRAUMA_DECAY
	_shake_time += delta * 22.0
	var shake := _trauma * _trauma
	var rot := Vector3(
			_shake_noise.get_noise_2d(_shake_time, 11.0) * deg_to_rad(SHAKE_MAX_ROTATION.x),
			_shake_noise.get_noise_2d(_shake_time, 37.0) * deg_to_rad(SHAKE_MAX_ROTATION.y),
			_shake_noise.get_noise_2d(_shake_time, 71.0) * deg_to_rad(SHAKE_MAX_ROTATION.z)) * shake
	var offset := Vector3(
			_shake_noise.get_noise_2d(_shake_time, 101.0),
			_shake_noise.get_noise_2d(_shake_time, 131.0), 0.0) * SHAKE_MAX_OFFSET * shake

	# Landing dip: a damped spring.
	_land_velocity += (-_land_dip * 60.0 - _land_velocity * 9.0) * delta
	_land_dip += _land_velocity * delta

	var bob := Vector3(sin(_bob_phase) * BOB_LATERAL, -cos(2.0 * _bob_phase) * BOB_VERTICAL, 0.0) * _bob_weight
	var collapse := _collapse
	offset += bob + Vector3(0.0, _land_dip + _kill_lift - collapse * 1.22, collapse * 0.25)
	rot += Vector3(-collapse * 0.42, 0.0, collapse * 0.7 + sin(_bob_phase) * 0.006 * _bob_weight)
	_rig.transform = Transform3D(Basis.from_euler(rot), offset)


func _set_gamepad_mode(on: bool) -> void:
	if on != _using_gamepad:
		_using_gamepad = on
		_last_prompt = ""


func _update_mouse_mode() -> void:
	if not is_inside_tree():
		return
	var want_capture := (_control_enabled and _alive and Game.is_playing() and not Game.is_paused()
			and not Settings.use_touch_controls())
	if want_capture and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif not want_capture and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# --- Flashlight ------------------------------------------------------------------------------

func _update_flashlight(delta: float) -> void:
	# The beam trails the view a little and sways with the steps.
	var target := _camera.global_basis.get_rotation_quaternion()
	_flash_basis = _flash_basis.slerp(target, 1.0 - exp(-FLASHLIGHT_LAG * delta))
	var sway := Basis.from_euler(Vector3(
			-0.02 + cos(2.0 * _bob_phase) * 0.012 * _bob_weight,
			sin(_bob_phase) * 0.018 * _bob_weight, 0.0))
	_flash_pivot.global_basis = Basis(_flash_basis) * sway

	if not _flashlight_on:
		return
	var threat := 1.0 if _in_kill else _threat
	if _flicker_left > 0.0:
		_flicker_left -= delta
		if _flicker_left <= 0.0:
			_flicker_level = 1.0
	elif threat > FLICKER_THREAT or _collapse > 0.0:
		_flicker_timer -= delta
		if _flicker_timer <= 0.0:
			var severity := clampf((threat - FLICKER_THREAT) / (1.0 - FLICKER_THREAT), 0.0, 1.0)
			_flicker_level = randf_range(0.0, 0.45)
			_flicker_left = randf_range(0.04, 0.09 + 0.12 * severity)
			_flicker_timer = randf_range(0.15, 2.6 - 2.2 * severity)
	var hum := 1.0 + sin(Time.get_ticks_msec() * 0.031) * 0.015
	_flashlight.light_energy = FLASHLIGHT_ENERGY * _flicker_level * hum


func _apply_graphics(config: Dictionary) -> void:
	_camera.far = float(config.get("camera_far", 180.0))
	_flashlight.shadow_enabled = bool(config.get("flashlight_shadows", true))


# --- Survival ---------------------------------------------------------------------------------

func _update_stamina(delta: float) -> void:
	if _sprinting and Vector2(velocity.x, velocity.z).length() > WALK_SPEED * 0.8:
		stamina = maxf(0.0, stamina - SPRINT_STAMINA_DRAIN * delta)
		_since_sprint = 0.0
		if stamina <= 0.0 and not _exhausted:
			_exhausted = true
			_sprinting = false
			_set_breathing(true)
	else:
		_since_sprint += delta
		if _since_sprint >= STAMINA_REGEN_DELAY:
			stamina = minf(MAX_STAMINA, stamina + STAMINA_REGEN * delta)
	if _exhausted and stamina >= EXHAUSTED_UNLOCK:
		_exhausted = false
		_set_breathing(false)
	_emit_vitals(false)


func _update_survival(delta: float) -> void:
	if not _alive or _in_kill or not Game.is_playing():
		return
	var drain := HUNGER_DRAIN * (SPRINT_HUNGER_FACTOR if _sprinting else 1.0)
	var was_fed := hunger > 0.0
	hunger = maxf(0.0, hunger - drain * delta)
	if hunger <= 0.0:
		if was_fed:
			message_requested.emit("Your body is failing. Eat something now.")
		health = maxf(0.0, health - STARVE_DAMAGE * delta)
	else:
		health = minf(MAX_HEALTH, health + HEALTH_REGEN * delta)
	_emit_vitals(false)
	if health <= 0.0:
		_begin_starvation_collapse()


func _emit_vitals(force: bool) -> void:
	if force or absf(hunger - _sent_hunger) >= 0.05 or (hunger <= 0.0 and _sent_hunger > 0.0):
		_sent_hunger = hunger
		Events.hunger_changed.emit(hunger, MAX_HUNGER)
	if force or absf(health - _sent_health) >= 0.1 or (health <= 0.0 and _sent_health > 0.0) \
			or (health >= MAX_HEALTH and _sent_health < MAX_HEALTH):
		_sent_health = health
		Events.health_changed.emit(health, MAX_HEALTH)
	if force or absf(stamina - _sent_stamina) >= 0.25 or (stamina >= MAX_STAMINA and _sent_stamina < MAX_STAMINA) \
			or (stamina <= 0.0 and _sent_stamina > 0.0):
		_sent_stamina = stamina
		Events.stamina_changed.emit(stamina, MAX_STAMINA)


func _update_heartbeat(delta: float) -> void:
	if not _alive or hunger > 0.0 or not Game.is_playing():
		_heartbeat_timer = 0.0
		return
	_heartbeat_timer -= delta
	if _heartbeat_timer <= 0.0:
		var danger := 1.0 - health / MAX_HEALTH
		_heartbeat_timer = lerpf(1.05, 0.55, danger)
		Audio.play_2d(&"heartbeat", lerpf(-8.0, 0.0, danger), 1.0)
		Settings.vibrate(40, 0.35 + 0.4 * danger)


func _set_breathing(on: bool) -> void:
	if _breath == null:
		return
	if _breath_tween:
		_breath_tween.kill()
	_breath_tween = create_tween()
	if on:
		if not _breath.playing:
			_breath.volume_db = -40.0
			_breath.play()
		_breath_tween.tween_property(_breath, "volume_db", -4.0, 0.6)
	else:
		_breath_tween.tween_property(_breath, "volume_db", -60.0, 2.2).set_ease(Tween.EASE_IN)
		_breath_tween.tween_callback(Callable(_breath, "stop"))


func _begin_starvation_collapse() -> void:
	if not _alive:
		return
	_alive = false
	set_control_enabled(false)
	_cancel_eating()
	_set_breathing(false)
	_clear_prompt()
	Audio.play_2d(&"heartbeat", 2.0, 0.82)
	Audio.play_2d(&"body_drop", -10.0, 1.6)
	Settings.vibrate(250, 0.8)
	var tween := create_tween()
	tween.tween_property(self, "_collapse", 1.0, COLLAPSE_TIME).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tween.tween_callback(add_camera_trauma.bind(0.5))
	tween.tween_interval(0.6)
	tween.tween_callback(Game.trigger_death.bind(&"starvation"))


func _update_kill(delta: float) -> void:
	_kill_time += delta
	var target := global_position + Vector3.UP * 10.0
	if is_instance_valid(_killer):
		if _killer.has_method("get_head_position"):
			target = _killer.get_head_position()
		else:
			target = _killer.global_position + Vector3.UP * 10.0
	_turn_towards(target, KILL_TURN_RATE, delta)
	_kill_lift = smoothstep(0.2, 1.5, _kill_time) * KILL_LIFT
	_trauma = maxf(_trauma, 0.5 + 0.4 * smoothstep(0.0, 1.4, _kill_time))
	_camera.fov = lerpf(BASE_FOV, BASE_FOV - 14.0, smoothstep(0.1, 1.4, _kill_time))


# --- Eating ------------------------------------------------------------------------------------

func _on_eat_requested() -> void:
	if _eating:
		return
	if _inventory.is_empty():
		message_requested.emit("You have no food.")
	elif MAX_HUNGER - hunger < MIN_EAT_DEFICIT:
		message_requested.emit("You are not hungry.")
	else:
		eat_best_food()


func _start_eating(food_id: StringName) -> void:
	_eating = true
	_eating_food = food_id
	_eat_time = 0.0
	_bites = 0
	match food_id:
		FoodData.CANNED_BEANS:
			Audio.play_2d(&"can_open", -3.0, randf_range(0.96, 1.04))
		FoodData.RATION:
			Audio.play_2d(&"wrapper_rustle", -4.0, randf_range(0.95, 1.05))
	Events.noise_emitted.emit(global_position, NOISE_EAT)
	if _arms != null:
		_arms.play_eat(food_id, EAT_DURATION)


func _update_eating(delta: float) -> void:
	if not _eating:
		return
	_eat_time += delta
	if _arms == null:
		# No arms model: run the same timeline on our own (bites at ~30/55/80 %).
		var due := floori((_eat_time / EAT_DURATION - 0.05) * 4.0)
		if _bites < mini(due, 3):
			_on_arms_bite()
		if _eat_time >= EAT_DURATION:
			_finish_eating()
	elif _eat_time >= EAT_DURATION + 1.5:
		_finish_eating()


func _on_arms_bite() -> void:
	if not _eating:
		return
	_bites += 1
	if _eating_food == FoodData.APPLE:
		Audio.play_2d(&"apple_bite", -2.0, randf_range(0.94, 1.08))
		get_tree().create_timer(0.28, false).timeout.connect(_play_chew)
	else:
		_play_chew()
	Events.noise_emitted.emit(global_position, NOISE_EAT)


func _play_chew() -> void:
	if _eating:
		Audio.play_2d(&"chew", -5.0, randf_range(0.9, 1.1))


func _finish_eating() -> void:
	if not _eating:
		return
	_eating = false
	var before := hunger
	hunger = minf(MAX_HUNGER, hunger + FoodData.get_hunger_value(_eating_food))
	Audio.play_2d(&"swallow", -4.0, randf_range(0.95, 1.05))
	Events.food_eaten.emit(_eating_food, hunger - before)
	_emit_vitals(true)


func _cancel_eating() -> void:
	_eating = false


# --- Interaction -------------------------------------------------------------------------------

func _update_interaction() -> void:
	var target: Node = null
	if _control_enabled and _alive and _ray.is_colliding():
		target = _resolve_interactable(_ray.get_collider())
	_interact_target = target
	var text := ""
	if target != null:
		_target_usable = not target.has_method("can_interact") or bool(target.call("can_interact", self))
		var prompt := str(target.call("get_interact_prompt"))
		text = _prompt_prefix() + prompt if _target_usable else prompt
	else:
		_target_usable = false
	if text != _last_prompt:
		_last_prompt = text
		Events.interact_prompt_changed.emit(text)


func _resolve_interactable(collider: Object) -> Node:
	var node := collider as Node
	if node == null:
		return null
	if _is_interactable(node):
		return node
	var parent := node.get_parent()
	if parent != null and _is_interactable(parent):
		return parent
	for child in node.get_children():
		if _is_interactable(child):
			return child
	return null


func _is_interactable(node: Node) -> bool:
	return node.is_in_group("interactable") and node.has_method("interact") and node.has_method("get_interact_prompt")


func _prompt_prefix() -> String:
	if Settings.use_touch_controls():
		return "USE · "
	return "[A] " if _using_gamepad else "[E] "


func _try_interact() -> void:
	if _interact_target != null and is_instance_valid(_interact_target) and _target_usable:
		_interact_target.call("interact", self)


func _clear_prompt() -> void:
	_interact_target = null
	_target_usable = false
	if not _last_prompt.is_empty():
		_last_prompt = ""
		Events.interact_prompt_changed.emit("")


# --- Setup & events ------------------------------------------------------------------------------

func _load_arms() -> void:
	var scene := load(FP_ARMS_SCENE) as PackedScene
	if scene == null:
		push_warning("Player: %s missing, eating runs without arms" % FP_ARMS_SCENE)
		return
	_arms = scene.instantiate()
	_camera.add_child(_arms)
	if _arms.has_signal("bite"):
		_arms.connect("bite", _on_arms_bite)
	if _arms.has_signal("eat_finished"):
		_arms.connect("eat_finished", _finish_eating)


func _on_camera_shake(intensity: float, duration: float) -> void:
	var rate := 1.0 / maxf(duration, 0.25)
	_trauma_decay = rate if _trauma < 0.05 else minf(_trauma_decay, rate)
	add_camera_trauma(intensity)
	if intensity >= 0.6:
		Settings.vibrate(int(clampf(duration * 300.0, 60.0, 450.0)), clampf(intensity, 0.0, 1.0))


func _on_siren_head_footstep(step_position: Vector3, intensity: float) -> void:
	var near := clampf(1.0 - global_position.distance_to(step_position) / 70.0, 0.0, 1.0)
	var strength := intensity * near
	if strength > 0.08:
		Settings.vibrate(int(lerpf(35.0, 140.0, strength)), clampf(strength, 0.15, 1.0))


func _on_threat_level_changed(level: float) -> void:
	_threat = clampf(level, 0.0, 1.0)


func _on_entered_house(house_id: int) -> void:
	_house_id = house_id


func _on_exited_house(house_id: int) -> void:
	if _house_id == house_id:
		_house_id = -1


func _on_controls_changed() -> void:
	_last_prompt = ""
	_update_mouse_mode()


func _on_game_paused(_paused: bool) -> void:
	_update_mouse_mode()


func _on_gameplay_started() -> void:
	_update_mouse_mode()


func _on_run_ended() -> void:
	_clear_prompt()
	_set_breathing(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
