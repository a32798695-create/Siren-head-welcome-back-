class_name SirenHeadAI
extends Node3D
## Siren Head's brain.
##
## A state machine (dormant → intro → patrol ⇄ stalk ⇄ investigate → hunt →
## search / retreat → …, kill) steered by a director that blends
## Game.get_aggression() with the player's behaviour (staring, noise,
## closing in). It drives the SirenHeadModel (docs/ARCHITECTURE.md §7.1,
## loaded at runtime as child "Model") only through its contract API, moves
## kinematically over the world height field (AILocomotion), perceives the
## player with sight rays (AISenses), hides behind trunks while stalking
## (AIStalkPlanner) and speaks through its sirens (AIVoice). It emits the
## Siren Head signals of the Events bus: state changes, seen/unseen edges,
## footsteps, camera shakes, the threat level and the kill sequence.
## Other modules' nodes come from the "world", "player" and "helicopter"
## groups and are held untyped.

const STATE_DORMANT := &"dormant"
const STATE_INTRO := &"intro"
const STATE_PATROL := &"patrol"
const STATE_STALK := &"stalk"
const STATE_INVESTIGATE := &"investigate"
const STATE_HUNT := &"hunt"
const STATE_SEARCH := &"search"
const STATE_RETREAT := &"retreat"
const STATE_KILL := &"kill"
const STATES: Array[StringName] = [STATE_DORMANT, STATE_INTRO, STATE_PATROL, STATE_STALK,
		STATE_INVESTIGATE, STATE_HUNT, STATE_SEARCH, STATE_RETREAT, STATE_KILL]

const MODEL_SCENE := "res://scenes/models/siren_head_model.tscn"
## SirenHeadModel.Mode values (§7.1).
const MODE_IDLE := 0
const MODE_WALK := 1
const MODE_CRAWL := 2
const NO_POINT := Vector3(1.0e9, 0.0, 1.0e9)

# Intro reveal and the opening minute (§9.5).
const REVEAL_RIGHT := 32.0
const REVEAL_FORWARD := 6.0
## The reveal spot may move off the base point onto these rings (≤ 10 m)...
const REVEAL_RINGS: Array[float] = [4.0, 8.0]
const REVEAL_RING_POINTS := 8
## ...towards the fewest / most distant trees within this radius.
const REVEAL_CLEAR_RADIUS := 7.0
## Steepest ground it poses on for the reveal (normal.y; ≈ 32°).
const REVEAL_MIN_NORMAL_Y := 0.85
const EARLY_PHASE_TIME := 45.0
const EARLY_MIN_DISTANCE := 90.0
## Gameplay seconds during which it visibly walks away instead of vanishing.
const EARLY_WALKAWAY_TIME := 14.0

# Movement.
const WALK_SPEED_MIN := 2.2
const WALK_SPEED_MAX := 2.8
const CREEP_SPEED := 1.8
const SEARCH_SPEED := 3.0
const BESIEGE_SPEED := 4.5
const WALK_TURN_RATE := 1.1
const CRAWL_TURN_RATE := 2.6
const WALK_ACCEL := 1.4
const CRAWL_ACCEL := 6.5
## Minimum seconds between two teleports.
const TELEPORT_GAP := 6.0

# Director.
const STALK_RING_MIN := 25.0
const STALK_RING_MAX := 50.0
const STALK_APPROACH_DISTANCE := 90.0
const STALK_TELEPORT_DISTANCE := 140.0
const HUNT_WINDUP := 1.2
const HUNT_DROP_TIME := 0.45
const HUNT_SPEED_MIN := 7.0
const HUNT_SPEED_MAX := 8.5
const HUNT_MAX_TIME := 22.0
const HUNT_LOST_SIGHT_TIME := 5.0
const HUNT_COOLDOWN_MIN := 30.0
const HUNT_COOLDOWN_MAX := 50.0
const PROXIMITY_HUNT_DISTANCE := 18.0
const STARE_MIN_AGGRESSION := 0.35
const STARE_TIME_MAX := 4.0
const STARE_TIME_MIN := 2.5
## Staring this long below STARE_MIN_AGGRESSION makes it slip away instead.
const STARE_RETREAT_TIME := 6.0
const NOISE_HUNT_AGGRESSION := 0.6
const NOISE_HUNT_LOUDNESS := 0.5
const HEARING_PER_LOUDNESS := 60.0
const PROVOCATION_MAX := 0.15
const REFUGE_MARGIN := 5.0
const REFUGE_TIME_MIN := 8.0
const REFUGE_TIME_MAX := 12.0
const KILL_DISTANCE := 4.0
const KILL_DEATH_DELAY := 1.6
const FINAL_PHASE_TIME := 60.0
## Inside this range it tracks the player even without line of sight.
const SENSE_RANGE := 12.0

# Feedback.
const STATIC_RANGE := 60.0
const WALK_SHAKE := 0.55
const WALK_SHAKE_RANGE := 80.0
const CRAWL_SHAKE := 0.3
const CRAWL_SHAKE_RANGE := 60.0
const FOOTSTEP_RANGE := 160.0
const CRAWL_STEP_RANGE := 120.0
const THREAT_HUNT := 1.0
const THREAT_SEEN := 0.7
const THREAT_STALK := 0.45
const THREAT_NEAR := 0.25
const THREAT_FAR := 0.05
## Ceiling while it is only walking away in the opening (no hunting before
## EARLY_PHASE_TIME): seeing it there must not bring in the chase music, which
## Audio starts layering in at 0.55.
const THREAT_EARLY_MAX := 0.5

enum HuntPhase { WINDUP, CHASE, BESIEGE }

var _state: StringName = STATE_DORMANT
var _state_time: float = 0.0
var _active: bool = true
var _gameplay: bool = false
## Gameplay is running and Siren Head may interact with a living player.
var _live: bool = false
var _pending_intro: bool = false
## Gameplay seconds counted while live (cooldowns and episode timing).
var _clock: float = 0.0

var _model = null
var _world = null
var _player = null
var _helicopter = null
var _patrol_points := PackedVector3Array()

var _motor := AILocomotion.new()
var _senses := AISenses.new()
var _stalker := AIStalkPlanner.new()
var _voice := AIVoice.new()
var _rng := RandomNumberGenerator.new()

var _mode: int = MODE_IDLE
var _look_point := Vector3.ZERO
var _look_weight: float = 0.0
var _look_timer: float = 0.0
var _sense_timer: float = 0.0
var _player_house_id: int = -1

# Director.
var _aggression: float = 0.0
var _provocation: float = 0.0
var _last_hunt_end: float = -1000.0
var _next_stalk_at: float = 0.0
var _teleport_ready_at: float = 0.0

# Patrol and generic movement.
var _target := Vector3.ZERO
var _last_patrol_target := NO_POINT
var _walk_speed: float = 2.5
var _pause_left: float = 0.0
var _retarget_timer: float = 0.0

# Stalk.
var _stalk_ring: float = 45.0
var _stalk_duration: float = 45.0
var _creep_timer: float = 10.0
var _spot_check_timer: float = 0.0

# Investigate.
var _noise_position := Vector3.ZERO
var _listen_time: float = 0.0
var _listen_limit: float = 5.0

# Hunt.
var _hunt_phase: int = HuntPhase.WINDUP
var _phase_time: float = 0.0
var _hunt_time: float = 0.0
var _hunt_started_at: float = -1000.0
var _hunt_speed: float = HUNT_SPEED_MIN
var _drop_done: bool = false
var _resume_hunt: bool = false
var _refuge_house: Dictionary = {}
var _refuge_time: float = 0.0
var _refuge_limit: float = 10.0
var _refuge_dir: float = 1.0
var _scream_timer: float = 0.0

# Search.
var _search_points := PackedVector3Array()
var _search_index: int = 0
var _search_duration: float = 15.0

# Retreat.
var _retreat_distance: float = 70.0

# Kill.
var _kill_time: float = 0.0
var _death_sent: bool = false

# Feedback.
var _threat: float = 0.0
var _threat_sent: float = -1.0
var _threat_timer: float = 0.0
var _seen_sent: bool = false
var _feedback_live: bool = false


func _ready() -> void:
	add_to_group(&"siren_head")
	_rng.randomize()
	_motor.position = global_position
	_motor.yaw = global_rotation.y
	# Hidden until it is placed (intro reveal or first gameplay spot).
	visible = false
	_load_model()
	_setup_voice()
	Events.intro_started.connect(_on_intro_started)
	Events.gameplay_started.connect(_on_gameplay_started)
	Events.noise_emitted.connect(_on_noise_emitted)
	Events.player_entered_house.connect(_on_player_entered_house)
	Events.player_exited_house.connect(_on_player_exited_house)
	Events.player_died.connect(_on_player_died)
	Events.player_won.connect(_on_player_won)
	if Game.is_playing():
		_on_gameplay_started.call_deferred()


func _process(delta: float) -> void:
	if not _ensure_world():
		return
	var dt: float = minf(delta, 0.1)
	var has_player: bool = _refresh_player()
	_live = _active and _gameplay and has_player and Game.is_playing()
	if _live:
		_clock += dt
	_sense(dt, has_player)
	_update_aggression(dt)
	_tick_state(dt)
	_state_time += dt
	global_transform = _motor.get_transform()
	_update_model()
	_voice.update(dt, _state, _aggression, _final_minute())
	_update_feedback(dt)


# --- Public API -------------------------------------------------------------------------

## Current state: &"dormant", &"intro", &"patrol", &"stalk", &"investigate",
## &"hunt", &"search", &"retreat" or &"kill".
func get_state() -> StringName:
	return _state


## Effective aggression 0..1: the director curve plus provocation.
func get_aggression() -> float:
	return _aggression


## True while charging (including the wind-up and besieging a house) or killing.
func is_hunting() -> bool:
	return _state == STATE_HUNT or _state == STATE_KILL


## World point between the two sirens (kill-cam focus).
func get_head_position() -> Vector3:
	if _model != null and is_instance_valid(_model):
		return _model.get_head_position()
	return global_position + Vector3(0.0, AISenses.HEAD_HEIGHT, 0.0)


## World point of the chest (aim point of the intro reveal camera).
func get_chest_position() -> Vector3:
	if _model != null and is_instance_valid(_model):
		return _model.get_chest_position()
	return global_position + Vector3(0.0, AISenses.CHEST_HEIGHT, 0.0)


## Debug/test hook (also usable by cinematics): switches to `state`
## immediately. force_state(&"hunt") starts a hunt on the player at once
## (scream, drop to all fours, charge after the 1.2 s wind-up);
## force_state(&"stalk") picks a hiding spot on the ring around the player.
## Unknown states are ignored; hunt and kill need a living player.
func force_state(state: StringName) -> void:
	if not STATES.has(state):
		push_warning("SirenHeadAI.force_state: unknown state '%s'" % state)
		return
	if not _ensure_world():
		push_warning("SirenHeadAI.force_state: no world yet")
		return
	if state == STATE_INTRO:
		_start_intro()
		return
	if (state == STATE_HUNT or state == STATE_KILL) and not _refresh_player():
		push_warning("SirenHeadAI.force_state: '%s' needs a living player" % state)
		return
	if _state == STATE_DORMANT and state != STATE_DORMANT:
		visible = true
	_resume_hunt = false
	_change_state(state)


## Enables or freezes the AI. Inactive: dormant, silent, no threat feedback.
func set_active(active: bool) -> void:
	if active == _active:
		return
	_active = active
	if not active:
		_change_state(STATE_DORMANT)
		_voice.silence()
		_shutdown_feedback()
	elif _pending_intro and _ensure_world():
		_pending_intro = false
		_start_intro()
	elif _gameplay and _ensure_world():
		if not visible:
			_appear_far_away()
		_change_state(STATE_PATROL)


# --- Setup ------------------------------------------------------------------------------

func _load_model() -> void:
	var scene := load(MODEL_SCENE) as PackedScene
	if scene == null:
		push_error("SirenHeadAI: cannot load %s" % MODEL_SCENE)
		return
	_model = scene.instantiate()
	_model.name = "Model"
	add_child(_model)
	_model.connect(&"footstep", _on_model_footstep)
	_model.set_mode(MODE_IDLE)


func _setup_voice() -> void:
	var sockets: Array[Node3D] = []
	if _model != null:
		sockets.assign(_model.get_siren_sockets())
	if sockets.is_empty():
		var anchor := Marker3D.new()
		anchor.name = "VoiceAnchor"
		anchor.position = Vector3(0.0, AISenses.HEAD_HEIGHT, 0.0)
		add_child(anchor)
		sockets.append(anchor)
	_voice.setup(sockets[0], sockets[sockets.size() - 1])


## Finds the generated world once; false while there is none.
func _ensure_world() -> bool:
	if _world != null and is_instance_valid(_world):
		return true
	_world = null
	var world = get_tree().get_first_node_in_group(&"world")
	if world == null:
		return false
	if "is_generated" in world and not bool(world.is_generated):
		return false
	_world = world
	_motor.setup(world)
	_motor.position = _motor.snap(_motor.position)
	_patrol_points = world.get_patrol_points()
	if _patrol_points.is_empty():
		for k in 16:
			_patrol_points.append(world.get_random_ground_point(_rng, 8.0))
	if _model != null:
		_model.set_ground_sampler(Callable(world, &"get_height"))
	if _pending_intro and _active:
		_pending_intro = false
		_start_intro()
	return true


## Re-finds the player when needed; true while a living player exists.
func _refresh_player() -> bool:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player")
	return _player != null and bool(_player.is_alive())


# --- State machine ------------------------------------------------------------------------

func _change_state(new_state: StringName) -> void:
	var previous: StringName = _state
	if previous == STATE_HUNT and new_state != STATE_KILL:
		_last_hunt_end = _clock
	if previous == STATE_INTRO and _model != null:
		_model.set_idle_sway(0.0)
	_state = new_state
	_state_time = 0.0
	match new_state:
		STATE_DORMANT:
			_set_mode(MODE_IDLE)
			_look_weight = 0.0
		STATE_INTRO:
			_set_mode(MODE_IDLE)
			if _model != null:
				_model.set_idle_sway(0.3)
		STATE_PATROL:
			_enter_patrol()
		STATE_STALK:
			_enter_stalk()
		STATE_INVESTIGATE:
			_enter_investigate()
		STATE_HUNT:
			_enter_hunt()
		STATE_SEARCH:
			_enter_search()
		STATE_RETREAT:
			_enter_retreat()
		STATE_KILL:
			_enter_kill()
	_voice.on_state_changed(new_state, _final_minute())
	Events.siren_head_state_changed.emit(new_state)


func _tick_state(dt: float) -> void:
	match _state:
		STATE_DORMANT:
			_motor.brake(dt)
		STATE_INTRO:
			_tick_intro(dt)
		STATE_PATROL:
			_tick_patrol(dt)
		STATE_STALK:
			_tick_stalk(dt)
		STATE_INVESTIGATE:
			_tick_investigate(dt)
		STATE_HUNT:
			_tick_hunt(dt)
		STATE_SEARCH:
			_tick_search(dt)
		STATE_RETREAT:
			_tick_retreat(dt)
		STATE_KILL:
			_tick_kill(dt)


# --- Intro ---------------------------------------------------------------------------------

## §9.5: stand at the reveal point, idle, watching the helicopter. Nothing is
## perceived in this state (no senses, threat or seen events), so the
## cutscene camera and the helicopter searchlight do not disturb it.
func _start_intro() -> void:
	var spawn: Transform3D = _world.get_spawn_transform()
	_motor.teleport(_reveal_point(spawn), spawn.origin)
	global_transform = _motor.get_transform()
	visible = true
	_change_state(STATE_INTRO)


## The clearest standing spot within 10 m of spawn + right × 32 + forward × 6:
## the base point and two rings of eight (4 m, 8 m) are scored by their trees
## within 7 m; points in or against a house, on steep ground, outside the play
## area or touching a trunk are rejected. Deterministic: the same world always
## gives the same spot, and ties go to the point nearest the base.
func _reveal_point(spawn: Transform3D) -> Vector3:
	var right: Vector3 = _flat(spawn.basis.x).normalized()
	var forward: Vector3 = _flat(-spawn.basis.z).normalized()
	var base: Vector3 = spawn.origin + right * REVEAL_RIGHT + forward * REVEAL_FORWARD
	var candidates := PackedVector3Array([base])
	for ring: float in REVEAL_RINGS:
		for k in REVEAL_RING_POINTS:
			var angle: float = TAU * float(k) / float(REVEAL_RING_POINTS)
			candidates.append(base + right.rotated(Vector3.UP, angle) * ring)
	var best := NO_POINT
	var best_score: float = INF
	for candidate: Vector3 in candidates:
		var score: float = _reveal_clutter(candidate)
		if score == INF:
			continue
		score += _horizontal_distance(candidate, base) * 0.01
		if score < best_score:
			best_score = score
			best = candidate
	if best == NO_POINT:
		return _motor.legalize(base)
	return _motor.snap(best)


## Tree clutter around a candidate reveal spot (lower is clearer): every tree
## within REVEAL_CLEAR_RADIUS counts, nearer and thicker ones more. INF where
## Siren Head cannot stand.
func _reveal_clutter(p: Vector3) -> float:
	if not _motor.in_bounds(p) or _motor.blocked_by_house(p):
		return INF
	var ground: Vector3 = _motor.snap(p)
	if int(_world.get_house_at(ground + Vector3(0.0, 1.0, 0.0))) >= 0:
		return INF
	var normal: Vector3 = _world.get_normal(p.x, p.z)
	if normal.y < REVEAL_MIN_NORMAL_Y:
		return INF
	var clutter: float = 0.0
	for tree: Vector4 in _world.get_trees_in_radius(ground, REVEAL_CLEAR_RADIUS):
		var gap: float = Vector2(tree.x - p.x, tree.z - p.z).length() - tree.w
		if gap < AILocomotion.BODY_RADIUS + 0.4:
			return INF
		var near: float = 1.0 - clampf(gap / REVEAL_CLEAR_RADIUS, 0.0, 1.0)
		clutter += 0.3 + near * near
	return clutter


func _tick_intro(dt: float) -> void:
	if _helicopter == null or not is_instance_valid(_helicopter):
		_helicopter = get_tree().get_first_node_in_group(&"helicopter")
	if _helicopter == null:
		_motor.brake(dt)
		return
	var heli_position: Vector3 = _helicopter.global_position
	_look_point = heli_position
	_look_weight = 1.0
	_motor.face_point(heli_position, dt, 0.35, 2.0)


# --- Patrol --------------------------------------------------------------------------------

func _enter_patrol() -> void:
	_set_mode(MODE_WALK)
	_pause_left = 0.0
	_retarget_timer = 0.0
	_walk_speed = _rng.randf_range(WALK_SPEED_MIN, WALK_SPEED_MAX)
	_target = _pick_away_point() if _live and _early_phase() else _pick_patrol_target()


func _tick_patrol(dt: float) -> void:
	if _live and _early_phase():
		_tick_patrol_early(dt)
		return
	if _check_hunt_triggers(dt) or _check_stalk_start():
		return
	if _pause_left > 0.0:
		_pause_left -= dt
		_motor.brake(dt, 2.0)
		_look_around(dt)
		if _pause_left <= 0.0:
			_target = _pick_patrol_target()
			_walk_speed = _rng.randf_range(WALK_SPEED_MIN, WALK_SPEED_MAX)
		return
	var remaining: float = _motor.move_towards(_target, _walk_speed, dt, WALK_TURN_RATE, WALK_ACCEL, 2.5)
	_glance_at_player(0.5)
	if remaining <= 3.0:
		_pause_left = _rng.randf_range(2.0, 5.0)


## The opening: walk away from the player and keep more than 90 m away.
func _tick_patrol_early(dt: float) -> void:
	_retarget_timer -= dt
	if _retarget_timer <= 0.0 or _horizontal_distance(_motor.position, _target) < 4.0:
		_retarget_timer = 6.0
		_target = _pick_away_point()
	_motor.move_towards(_target, WALK_SPEED_MAX, dt, WALK_TURN_RATE, WALK_ACCEL, 3.0)
	_glance_at_player(0.7)
	if float(Game.elapsed) >= EARLY_WALKAWAY_TIME and _senses.distance < EARLY_MIN_DISTANCE \
			and _clock >= _teleport_ready_at and _unseen_now():
		_vanish(EARLY_MIN_DISTANCE + 30.0)
		_target = _pick_away_point()


## Starts a stalking episode when the director allows it. Returns true when
## the state changed; otherwise it may redirect the patrol towards the player.
func _check_stalk_start() -> bool:
	if not _live or _senses.indoors:
		return false
	if _clock < _next_stalk_at and not _final_minute():
		return false
	var distance: float = _senses.distance
	if distance <= STALK_APPROACH_DISTANCE:
		_change_state(STATE_STALK)
		return true
	if distance >= STALK_TELEPORT_DISTANCE and _clock >= _teleport_ready_at and _unseen_now():
		var player_position: Vector3 = _player_position()
		if _stalker.pick(_world, _senses, _motor, player_position, STALK_RING_MAX - 3.0, _motor.position, NO_POINT, _rng) \
				and not _senses.body_visible_at(_stalker.spot):
			_teleport(_stalker.spot, true)
			_change_state(STATE_STALK)
			return true
	# Close the distance on foot.
	_target = _player_position()
	_pause_left = 0.0
	return false


# --- Stalk ---------------------------------------------------------------------------------

func _enter_stalk() -> void:
	_set_mode(MODE_WALK)
	_stalk_ring = lerpf(46.0, 34.0, _aggression)
	_stalk_duration = lerpf(35.0, 70.0, _aggression) + _rng.randf_range(-5.0, 5.0)
	_creep_timer = _rng.randf_range(8.0, 14.0)
	_spot_check_timer = 0.0
	if not _stalker.is_spot_valid(_stalk_center()):
		_repick_spot()


func _tick_stalk(dt: float) -> void:
	if not _live:
		_change_state(STATE_PATROL)
		return
	if _check_hunt_triggers(dt):
		return
	if _senses.distance < PROXIMITY_HUNT_DISTANCE:
		# Too close while not allowed to attack: slip away.
		_change_state(STATE_RETREAT)
		return
	if _aggression < STARE_MIN_AGGRESSION and _senses.stare_time >= STARE_RETREAT_TIME:
		_change_state(STATE_RETREAT)
		return
	if _state_time >= _stalk_duration and not _final_minute():
		_end_stalk()
		return
	var center: Vector3 = _stalk_center()
	_look_at_player(1.0)
	# Freeze while the player looks this way (even if a trunk hides it).
	if _senses.seen or _senses.in_view:
		_motor.brake(dt, 3.0)
		return
	_spot_check_timer -= dt
	if _spot_check_timer <= 0.0:
		_spot_check_timer = 1.0
		if not _stalker.is_spot_valid(center):
			_repick_spot()
	_creep_timer -= dt
	if _creep_timer <= 0.0:
		_creep_timer = _rng.randf_range(8.0, 14.0) * lerpf(1.0, 0.6, _aggression)
		_stalk_ring = maxf(STALK_RING_MIN + 1.0, _stalk_ring - _rng.randf_range(3.0, 6.0))
		_repick_spot()
	if _stalker.has_spot and _horizontal_distance(_motor.position, _stalker.spot) > 0.9:
		var far: bool = _horizontal_distance(_motor.position, _stalker.spot) > 15.0
		_motor.move_towards(_stalker.spot, WALK_SPEED_MIN if far else CREEP_SPEED, dt, WALK_TURN_RATE, WALK_ACCEL, 0.6)
	else:
		_motor.face_point(center, dt, 0.5, 2.0)


## Chooses a new hiding spot; jumps there when the walk would be long and
## neither the old nor the new spot can be seen.
func _repick_spot() -> void:
	var center: Vector3 = _stalk_center()
	var leaving: Vector3 = _stalker.spot if _stalker.has_spot else NO_POINT
	if not _stalker.pick(_world, _senses, _motor, center, _stalk_ring, _motor.position, leaving, _rng):
		_stalker.clear()
		return
	var travel: float = _horizontal_distance(_motor.position, _stalker.spot)
	if travel > 20.0 and _clock >= _teleport_ready_at \
			and _horizontal_distance(_stalker.spot, center) >= STALK_RING_MIN \
			and _unseen_now() and not _senses.body_visible_at(_stalker.spot):
		_teleport(_stalker.spot, true)


func _end_stalk() -> void:
	_next_stalk_at = _clock + _stalk_gap()
	_change_state(STATE_RETREAT if _rng.randf() < 0.5 else STATE_PATROL)


## The player, or the house the player hides in.
func _stalk_center() -> Vector3:
	if _senses.indoors:
		var house: Dictionary = _current_house()
		if not house.is_empty():
			return house["center"]
	return _player_position()


func _stalk_gap() -> float:
	if _final_minute():
		return 2.0
	return lerpf(45.0, 10.0, _aggression) + _rng.randf_range(0.0, 10.0)


# --- Investigate -----------------------------------------------------------------------------

func _enter_investigate() -> void:
	_set_mode(MODE_WALK)
	_listen_time = 0.0
	_listen_limit = _rng.randf_range(4.0, 6.0)
	_walk_speed = WALK_SPEED_MAX + 0.4


func _tick_investigate(dt: float) -> void:
	if not _live:
		_change_state(STATE_PATROL)
		return
	if _check_hunt_triggers(dt):
		return
	if _senses.sees_player and _senses.distance <= STALK_RING_MAX + 10.0:
		_change_state(STATE_STALK)
		return
	if _state_time > 40.0:
		_change_state(STATE_PATROL)
		return
	var remaining: float = _motor.move_towards(_noise_position, _walk_speed, dt, WALK_TURN_RATE, WALK_ACCEL, 5.0)
	if remaining > 6.0:
		_look_point = _noise_position + Vector3(0.0, 1.5, 0.0)
		_look_weight = 0.8
		return
	_listen_time += dt
	_look_around(dt)
	if _listen_time >= _listen_limit:
		_next_stalk_at = minf(_next_stalk_at, _clock + 5.0)
		_change_state(STATE_PATROL)


# --- Hunt ------------------------------------------------------------------------------------

func _start_hunt() -> void:
	_resume_hunt = false
	_change_state(STATE_HUNT)


## Announces the charge: scream, drop onto all fours, then crawl after the player.
func _enter_hunt() -> void:
	if not _resume_hunt:
		_hunt_time = 0.0
		_hunt_started_at = _clock
	_resume_hunt = false
	_hunt_phase = HuntPhase.WINDUP
	_phase_time = 0.0
	_drop_done = _mode == MODE_CRAWL
	_hunt_speed = lerpf(HUNT_SPEED_MIN, HUNT_SPEED_MAX, _aggression)
	_set_mode(MODE_CRAWL)
	if _model != null:
		_model.play_scream(2.4)
	_voice.scream(4.0, _rng.randf_range(0.96, 1.04))
	_senses.stare_time = 0.0
	_provocation = 0.0
	_stalker.clear()


func _tick_hunt(dt: float) -> void:
	if not _live:
		_change_state(STATE_RETREAT)
		return
	_phase_time += dt
	match _hunt_phase:
		HuntPhase.WINDUP:
			_hunt_windup(dt)
		HuntPhase.CHASE:
			_hunt_chase(dt)
		HuntPhase.BESIEGE:
			_hunt_besiege(dt)


func _hunt_windup(dt: float) -> void:
	_motor.face_point(_player_position(), dt, CRAWL_TURN_RATE, 8.0)
	_look_at_player(1.0)
	if not _drop_done and _phase_time >= HUNT_DROP_TIME:
		_drop_done = true
		Audio.play_3d(&"body_drop", _motor.position, 2.0, 1.0, FOOTSTEP_RANGE)
		_shake_from(_motor.position, WALK_SHAKE, WALK_SHAKE_RANGE, 0.5)
	if _phase_time >= HUNT_WINDUP:
		_hunt_phase = HuntPhase.CHASE
		_phase_time = 0.0


func _hunt_chase(dt: float) -> void:
	_hunt_time += dt
	if _senses.indoors:
		_begin_besiege()
		return
	var player_position: Vector3 = _player_position()
	var close: bool = _horizontal_distance(_motor.position, player_position) <= SENSE_RANGE
	var target: Vector3 = player_position if (_senses.sees_player or close) else _senses.last_known_position
	_motor.move_towards(target, _hunt_speed, dt, CRAWL_TURN_RATE, CRAWL_ACCEL, 0.0)
	_look_at_player(1.0)
	if not bool(_player.is_indoors()) and _horizontal_distance(_motor.position, player_position) <= KILL_DISTANCE:
		_change_state(STATE_KILL)
		return
	if _senses.time_since_contact >= HUNT_LOST_SIGHT_TIME and not close:
		_change_state(STATE_SEARCH)
		return
	if _hunt_time >= HUNT_MAX_TIME:
		_change_state(STATE_RETREAT)


## The player reached a house: circle it screaming, then give up.
func _begin_besiege() -> void:
	_hunt_phase = HuntPhase.BESIEGE
	_phase_time = 0.0
	_refuge_house = _current_house()
	_refuge_time = 0.0
	_refuge_limit = _rng.randf_range(REFUGE_TIME_MIN, REFUGE_TIME_MAX)
	_refuge_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_scream_timer = 0.5


func _hunt_besiege(dt: float) -> void:
	_refuge_time += dt
	if not _senses.indoors:
		if _hunt_time < HUNT_MAX_TIME:
			_hunt_phase = HuntPhase.CHASE
			_phase_time = 0.0
		else:
			_change_state(STATE_RETREAT)
		return
	if _refuge_time >= _refuge_limit:
		_change_state(STATE_RETREAT)
		return
	var center: Vector3 = _refuge_house.get("center", _player_position())
	var radius: float = float(_refuge_house.get("radius", 5.0)) + REFUGE_MARGIN
	var rel: Vector3 = _flat(_motor.position - center)
	var angle: float = atan2(rel.z, rel.x) + _refuge_dir * 0.5
	var target: Vector3 = center + Vector3(cos(angle), 0.0, sin(angle)) * radius
	_motor.move_towards(target, BESIEGE_SPEED, dt, CRAWL_TURN_RATE, CRAWL_ACCEL, 0.0)
	_look_point = center + Vector3(0.0, 2.0, 0.0)
	_look_weight = 1.0
	_scream_timer -= dt
	if _scream_timer <= 0.0:
		_scream_timer = _rng.randf_range(2.5, 4.0)
		if _model != null:
			_model.play_scream(1.8)
		if _rng.randf() < 0.6:
			_voice.scream(3.0, _rng.randf_range(0.92, 1.06))
		else:
			_voice.broadcast(&"siren_warble", 1.0, _rng.randf_range(0.95, 1.08))


## Hunts are allowed: live, after the first 45 s, player outdoors, cooled down.
func _hunt_ready() -> bool:
	return _live and _aggression > 0.0 and not _senses.indoors \
			and _clock - _last_hunt_end >= lerpf(HUNT_COOLDOWN_MAX, HUNT_COOLDOWN_MIN, _aggression)


## Proximity, staring and the director's own impulse start a hunt.
func _check_hunt_triggers(dt: float) -> bool:
	if not _hunt_ready():
		return false
	if _senses.distance <= PROXIMITY_HUNT_DISTANCE:
		_start_hunt()
		return true
	if _aggression >= STARE_MIN_AGGRESSION and _senses.stare_time >= _stare_threshold():
		_start_hunt()
		return true
	if _senses.sees_player and (_state == STATE_STALK or _state == STATE_INVESTIGATE or _state == STATE_SEARCH):
		var rate: float = _impulse_rate()
		if rate > 0.0 and _rng.randf() < rate * dt:
			_start_hunt()
			return true
	return false


## Seconds of staring that provoke a hunt (4 s at aggression 0.35 → 2.5 s at 1).
func _stare_threshold() -> float:
	var t: float = clampf(inverse_lerp(STARE_MIN_AGGRESSION, 1.0, _aggression), 0.0, 1.0)
	return lerpf(STARE_TIME_MAX, STARE_TIME_MIN, t)


## Chance per second of charging at a visible player on its own.
func _impulse_rate() -> float:
	if _final_minute():
		return 0.5
	if _aggression < 0.45:
		return 0.0
	return lerpf(0.02, 0.1, clampf(inverse_lerp(0.45, 1.0, _aggression), 0.0, 1.0))


# --- Search ----------------------------------------------------------------------------------

func _enter_search() -> void:
	_set_mode(MODE_WALK)
	var center: Vector3 = _motor.legalize(_senses.last_known_position)
	_search_points = PackedVector3Array([center])
	for k in 2:
		var angle: float = _rng.randf() * TAU
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(8.0, 18.0)
		_search_points.append(_motor.legalize(center + offset))
	_search_index = 0
	_pause_left = 0.0
	_search_duration = _rng.randf_range(12.0, 18.0)


func _tick_search(dt: float) -> void:
	if not _live:
		_change_state(STATE_PATROL)
		return
	if _senses.sees_player and not _senses.indoors:
		if _hunt_time < HUNT_MAX_TIME and _clock - _hunt_started_at < 45.0:
			_resume_hunt = true
			_change_state(STATE_HUNT)
		else:
			_change_state(STATE_STALK)
		return
	if _check_hunt_triggers(dt):
		return
	if _state_time >= _search_duration:
		_change_state(STATE_RETREAT if _rng.randf() < 0.6 else STATE_PATROL)
		return
	if _pause_left > 0.0:
		_pause_left -= dt
		_motor.brake(dt, 3.0)
		_look_around(dt)
		return
	var point: Vector3 = _search_points[_search_index % _search_points.size()]
	var remaining: float = _motor.move_towards(point, SEARCH_SPEED, dt, WALK_TURN_RATE * 1.3, WALK_ACCEL * 1.5, 2.0)
	_look_weight = 0.0
	if remaining <= 2.5:
		_search_index += 1
		_pause_left = _rng.randf_range(2.0, 3.5)


# --- Retreat ---------------------------------------------------------------------------------

func _enter_retreat() -> void:
	_set_mode(MODE_WALK)
	_retreat_distance = 35.0 if _final_minute() else 70.0
	_target = _away_point(80.0)
	_walk_speed = 2.6
	_stalker.clear()


func _tick_retreat(dt: float) -> void:
	if _live and _senses.distance <= PROXIMITY_HUNT_DISTANCE and _check_hunt_triggers(dt):
		return
	var remaining: float = _motor.move_towards(_target, _walk_speed, dt, WALK_TURN_RATE, WALK_ACCEL, 3.0)
	_look_weight = 0.0
	if remaining <= 4.0:
		_target = _away_point(60.0)
	if not _live:
		return
	var far_enough: bool = _senses.distance >= _retreat_distance or _state_time >= 25.0
	if far_enough and _clock >= _teleport_ready_at and _unseen_now():
		_vanish(60.0 if _final_minute() else 110.0)
		_change_state(STATE_PATROL)


# --- Kill ------------------------------------------------------------------------------------

func _enter_kill() -> void:
	_kill_time = 0.0
	_death_sent = false
	_set_mode(MODE_IDLE)
	_voice.silence()
	var eye: Vector3 = _player.get_eye_position()
	Events.kill_sequence_started.emit(self)
	_player.start_kill_sequence(self)
	if _model != null:
		_model.play_grab(eye)
	Audio.play_2d(&"siren_scream", 4.0, 0.94)
	Settings.vibrate(1400, 1.0)


func _tick_kill(dt: float) -> void:
	_kill_time += dt
	_motor.face_point(_player_position(), dt, 3.0, 14.0)
	_look_at_player(1.0)
	if not _death_sent and _kill_time >= KILL_DEATH_DELAY:
		_death_sent = true
		Game.trigger_death(&"siren_head")


# --- Director helpers --------------------------------------------------------------------------

func _update_aggression(dt: float) -> void:
	var base: float = float(Game.get_aggression()) if _gameplay else 0.0
	if base <= 0.0:
		_aggression = 0.0
		_provocation = 0.0
		return
	if _senses.looked_at:
		_provocation += 0.015 * dt
	_provocation = clampf(_provocation - 0.004 * dt, 0.0, PROVOCATION_MAX)
	_aggression = clampf(base + _provocation, 0.0, 1.0)


func _early_phase() -> bool:
	return float(Game.elapsed) < EARLY_PHASE_TIME


func _final_minute() -> bool:
	return _gameplay and float(Game.get_remaining_time()) <= FINAL_PHASE_TIME


## A patrol waypoint at a director-chosen distance from the player.
func _pick_patrol_target() -> Vector3:
	var player_position: Vector3 = _player_position()
	var desired: float = lerpf(110.0, 55.0, _aggression)
	var best: Vector3 = _away_point(40.0)
	var best_score: float = -INF
	for p: Vector3 in _patrol_points:
		if p.distance_to(_last_patrol_target) < 5.0:
			continue
		var travel: float = _horizontal_distance(p, _motor.position)
		var from_player: float = _horizontal_distance(p, player_position)
		if travel < 12.0 or (_gameplay and from_player < 30.0):
			continue
		var score: float = -absf(from_player - desired) / 25.0 - travel / 160.0 + _rng.randf()
		if score > best_score:
			best_score = score
			best = p
	_last_patrol_target = best
	return best


## A waypoint that leads away from the player (the opening minute).
func _pick_away_point() -> Vector3:
	var player_position: Vector3 = _player_position()
	var away: Vector3 = _flat(_motor.position - player_position).normalized()
	var best := Vector3.ZERO
	var best_score: float = -INF
	for p: Vector3 in _patrol_points:
		var from_player: float = _horizontal_distance(p, player_position)
		if from_player < EARLY_MIN_DISTANCE + 15.0:
			continue
		var to_point: Vector3 = _flat(p - _motor.position)
		var travel: float = to_point.length()
		if travel < 5.0:
			continue
		var score: float = from_player / 60.0 - travel / 80.0 + to_point.normalized().dot(away) * 1.5
		if score > best_score:
			best_score = score
			best = p
	if best_score == -INF:
		return _away_point(60.0)
	return best


## A legal point about `distance` metres further from the player.
func _away_point(distance: float) -> Vector3:
	var player_position: Vector3 = _player_position()
	var away: Vector3 = _flat(_motor.position - player_position)
	if away.length_squared() < 0.01:
		away = _motor.facing()
	away = away.normalized()
	var best: Vector3 = _motor.position
	var best_distance: float = -1.0
	for angle: float in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8]:
		var candidate: Vector3 = _motor.clamp_to_bounds(_motor.position + away.rotated(Vector3.UP, angle) * distance)
		if _motor.blocked_by_house(candidate):
			continue
		var from_player: float = _horizontal_distance(candidate, player_position)
		if from_player > best_distance + 5.0:
			best_distance = from_player
			best = candidate
	return _motor.snap(best)


## First appearance without the intro: somewhere far away and out of sight.
func _appear_far_away() -> void:
	if _refresh_player():
		_sample_senses()
	_vanish(EARLY_MIN_DISTANCE + 40.0)
	visible = true


## Teleport gate: no part of Siren Head can be noticed on the player's screen,
## judged by the last sample and again by this frame's camera (a fast turn
## between two samples must not catch it vanishing). Also refreshes the camera
## used by the hidden-destination checks that follow.
func _unseen_now() -> bool:
	if _senses.visible:
		return false
	if _player == null or not is_instance_valid(_player):
		return true
	_senses.refresh_view(_player)
	return not _senses.body_visible_at(_motor.position)


## Disappears and reappears somewhere unseen at least `min_distance` away.
func _vanish(min_distance: float) -> void:
	var point: Vector3 = _stalker.pick_hidden_point(_world, _senses, _motor, _player_position(), min_distance, _rng)
	_teleport(point, false)


func _teleport(point: Vector3, keep_spot: bool) -> void:
	_motor.teleport(point, _player_position())
	global_transform = _motor.get_transform()
	_teleport_ready_at = _clock + TELEPORT_GAP
	if not keep_spot:
		_stalker.clear()
	# Perceive from the new spot right away (no decisions on stale samples).
	if _player != null and is_instance_valid(_player) and bool(_player.is_alive()):
		_sample_senses()
		_sense_timer = AISenses.INTERVAL


func _current_house() -> Dictionary:
	var id: int = _player_house_id
	if id < 0 and _world != null:
		id = int(_world.get_house_at(_player_position()))
	if id < 0:
		return {}
	return _motor.house_by_id(id)


func _player_position() -> Vector3:
	if _player != null and is_instance_valid(_player):
		return _player.global_position
	return _senses.player_position


# --- Senses, model and feedback -------------------------------------------------------------

func _sense(dt: float, has_player: bool) -> void:
	if not has_player or _state == STATE_DORMANT or _state == STATE_INTRO:
		return
	_senses.update_distance(_motor.position, _player.global_position)
	_sense_timer -= dt
	if _sense_timer > 0.0:
		return
	_sense_timer = AISenses.INTERVAL
	_sample_senses()


func _sample_senses() -> void:
	var root: Vector3 = _motor.position
	var chest: Vector3 = get_chest_position()
	var hips: Vector3 = root.lerp(chest, 0.6)
	_senses.update(get_world_3d().direct_space_state, _player, root, get_head_position(), chest, hips, AISenses.INTERVAL)


func _update_model() -> void:
	if _model == null or not is_instance_valid(_model):
		return
	if _mode != MODE_CRAWL:
		_set_mode(MODE_WALK if _motor.ground_speed > 0.25 else MODE_IDLE)
	_model.set_move_speed(_motor.ground_speed)
	_model.set_look_target(_look_point, _look_weight)


func _set_mode(mode: int) -> void:
	if mode == _mode:
		return
	_mode = mode
	if _model != null and is_instance_valid(_model):
		_model.set_mode(mode)


func _look_at_player(weight: float) -> void:
	if _player != null and is_instance_valid(_player):
		_look_point = _player.get_eye_position()
		_look_weight = weight


## Turns the sirens to the player only when it is near and in sight.
func _glance_at_player(weight: float) -> void:
	if _senses.sees_player and _senses.distance < 80.0:
		_look_at_player(weight)
	else:
		_look_weight = 0.0


func _look_around(dt: float) -> void:
	_look_timer -= dt
	if _look_timer > 0.0:
		return
	_look_timer = _rng.randf_range(1.2, 2.6)
	var angle: float = _motor.yaw + _rng.randf_range(-1.4, 1.4)
	_look_point = _motor.position + Vector3(-sin(angle), 0.0, -cos(angle)) * 30.0 + Vector3(0.0, _rng.randf_range(2.0, 9.0), 0.0)
	_look_weight = 0.85


func _on_model_footstep(world_position: Vector3, strength: float) -> void:
	var crawling: bool = strength < 0.8
	if crawling:
		Audio.play_3d(&"crawl_thump", world_position, -1.0, _rng.randf_range(0.9, 1.12), CRAWL_STEP_RANGE)
	else:
		Audio.play_3d(&"footstep_boom", world_position, 0.0, _rng.randf_range(0.92, 1.06), FOOTSTEP_RANGE)
	Events.siren_head_footstep.emit(world_position, strength)
	if not _live:
		return
	if crawling:
		_shake_from(world_position, CRAWL_SHAKE, CRAWL_SHAKE_RANGE, 0.35)
	else:
		_shake_from(world_position, WALK_SHAKE, WALK_SHAKE_RANGE, 0.5)


## Camera shake scaled by (1 - distance / reach)².
func _shake_from(origin: Vector3, strength: float, reach: float, duration: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var k: float = clampf(1.0 - origin.distance_to(_player.global_position) / reach, 0.0, 1.0)
	var intensity: float = strength * k * k
	if intensity > 0.002:
		Events.camera_shake.emit(intensity, duration)


## Proximity static every frame, smoothed threat level, seen/unseen edges.
func _update_feedback(dt: float) -> void:
	if not _live:
		if _feedback_live:
			_shutdown_feedback()
		return
	_feedback_live = true
	var distance: float = _horizontal_distance(_motor.position, _player_position())
	Audio.set_proximity_static(clampf(1.0 - distance / STATIC_RANGE, 0.0, 1.0))
	var target: float = _threat_target()
	var rate: float = 2.0 if target > _threat else 0.35
	_threat += (target - _threat) * (1.0 - exp(-rate * dt))
	_threat_timer -= dt
	if _threat_timer <= 0.0 and absf(_threat - _threat_sent) >= 0.01:
		_threat_timer = 0.1
		_threat_sent = _threat
		Events.threat_level_changed.emit(_threat)
	if _senses.seen != _seen_sent:
		_seen_sent = _senses.seen
		Events.siren_head_seen.emit(_seen_sent)


func _threat_target() -> float:
	if _state == STATE_HUNT or _state == STATE_KILL:
		return THREAT_HUNT
	if _senses.seen:
		return minf(THREAT_SEEN, THREAT_EARLY_MAX) if _early_phase() else THREAT_SEEN
	var distance: float = _senses.distance
	if (_state == STATE_STALK or _state == STATE_INVESTIGATE or _state == STATE_SEARCH) and distance < STALK_RING_MAX:
		return THREAT_STALK
	if distance < EARLY_MIN_DISTANCE:
		return THREAT_NEAR
	return THREAT_FAR


func _shutdown_feedback() -> void:
	_feedback_live = false
	_threat = 0.0
	if _threat_sent != 0.0:
		_threat_sent = 0.0
		Events.threat_level_changed.emit(0.0)
	Audio.set_proximity_static(0.0)
	if _seen_sent:
		_seen_sent = false
		Events.siren_head_seen.emit(false)
	_senses.reset_contact()


# --- Event handlers -------------------------------------------------------------------------

func _on_intro_started() -> void:
	if not _active or not _ensure_world():
		_pending_intro = true
		return
	_start_intro()


func _on_gameplay_started() -> void:
	if _gameplay:
		return
	_gameplay = true
	_last_hunt_end = -1000.0
	_next_stalk_at = EARLY_PHASE_TIME + _rng.randf_range(5.0, 20.0)
	_pending_intro = false
	if not _active or not _ensure_world():
		return
	if _state != STATE_INTRO:
		# No intro reveal this run (Retry skips it): start far away, out of sight.
		_appear_far_away()
	_change_state(STATE_PATROL)


func _on_noise_emitted(noise_position: Vector3, loudness: float) -> void:
	if not _live or _early_phase():
		return
	if not (_state == STATE_PATROL or _state == STATE_STALK or _state == STATE_INVESTIGATE or _state == STATE_SEARCH):
		return
	if _horizontal_distance(noise_position, _motor.position) > loudness * HEARING_PER_LOUDNESS:
		return
	_provocation = minf(_provocation + (0.03 if loudness >= NOISE_HUNT_LOUDNESS else 0.01), PROVOCATION_MAX)
	if loudness >= NOISE_HUNT_LOUDNESS and _aggression >= NOISE_HUNT_AGGRESSION and _hunt_ready():
		# Treat the noise as contact so the charge heads for it.
		_senses.last_known_position = noise_position
		_senses.time_since_contact = 0.0
		_start_hunt()
		return
	if _state == STATE_STALK and _senses.sees_player:
		return
	var heard_at: Vector3 = _motor.legalize(noise_position)
	if _state == STATE_SEARCH:
		_search_points[_search_index % _search_points.size()] = heard_at
		_pause_left = 0.0
		return
	_noise_position = heard_at
	if _state == STATE_INVESTIGATE:
		_listen_time = 0.0
	else:
		_change_state(STATE_INVESTIGATE)


func _on_player_entered_house(house_id: int) -> void:
	_player_house_id = house_id


func _on_player_exited_house(house_id: int) -> void:
	if _player_house_id == house_id:
		_player_house_id = -1


func _on_player_died(_cause: StringName) -> void:
	_gameplay = false
	_shutdown_feedback()
	if _state != STATE_KILL:
		_change_state(STATE_DORMANT)


func _on_player_won() -> void:
	_gameplay = false
	_shutdown_feedback()
	if _state != STATE_KILL and _state != STATE_DORMANT:
		_change_state(STATE_RETREAT)


# --- Math helpers ------------------------------------------------------------------------------

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


static func _horizontal_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
