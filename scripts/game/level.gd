class_name GameLevel
extends Node3D
## The game level (scenes/game.tscn, root "Level"); docs/ARCHITECTURE.md §5, §9.
##
## Wires a run together: puts the player on the world's spawn point, scatters
## food over the houses' loot points, warms the GL shaders up behind the
## LOADING curtain, starts the night ambience, then plays the helicopter intro
## (or, on Retry, hands control over straight away). At the end of the run it
## stages the death cut and the end screen, or the rescue sequence and the
## victory screen.

## Share of the world's loot points that receive food.
const LOOT_FILL := 0.65
## The houses nearest to the spawn always contain at least one food item.
const GUARANTEED_FOOD_HOUSES := 2
## Frames rendered from each warm-up view.
const WARMUP_FRAMES := 2
const WIND_VOLUME_DB := -2.0
const INSECTS_VOLUME_DB := -15.0
const MUSIC_VOLUME_DB := -3.0
const STARVATION_SCREEN_DELAY := 0.9
const KILL_SCREEN_DELAY := 0.15

@onready var _world = $World
@onready var _player: Player = $Player
@onready var _intro: HelicopterIntro = $IntroCutscene
@onready var _loot: Node3D = $Loot
@onready var _hud = $UI/HUD
@onready var _end_screen = $UI/EndScreen

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _insects = null


func _ready() -> void:
	_rng.randomize()
	Events.gameplay_started.connect(_on_gameplay_started)
	Events.player_died.connect(_on_player_died)
	Events.player_won.connect(_on_player_won)
	if not bool(_world.is_generated):
		await _world.generation_finished
	_begin_run()


# --- Run setup -------------------------------------------------------------------------------

func _begin_run() -> void:
	var spawn: Transform3D = _world.get_spawn_transform()
	_player.place_at(spawn)
	_player.set_control_enabled(false)
	_spawn_loot(spawn.origin)
	var skip_intro := Game.should_skip_intro()
	if not skip_intro:
		_intro.prepare(_world, _player)
	_start_ambience()
	await _warm_up_shaders(skip_intro)
	if skip_intro:
		# Retry: straight back into the forest, on your feet, light on.
		_player.get_camera().make_current()
		_player.set_flashlight(true, true)
		_player.set_control_enabled(true)
		Game.begin_gameplay()
		Game.reveal_scene(0.9)
	else:
		_player.set_flashlight(false, true)
		Game.begin_intro()
		_intro.play()
		Game.reveal_scene(0.25)


func _start_ambience() -> void:
	Audio.play_ambience(&"wind_loop", 3.0, WIND_VOLUME_DB)
	_insects = Audio.create_2d_emitter(&"night_insects_loop", self, true, INSECTS_VOLUME_DB, &"Ambience")


## Fills ~65 % of the loot points (apple 45 % / beans 35 % / ration 20 %),
## always including the houses nearest to the spawn.
func _spawn_loot(spawn_position: Vector3) -> void:
	var points: Array[Transform3D] = []
	points.assign(_world.get_loot_spawn_points())
	if points.is_empty():
		return
	var by_house: Dictionary[int, Array] = {}
	for i in points.size():
		var house_id := int(_world.get_house_at(points[i].origin + Vector3.UP * 0.3))
		if not by_house.has(house_id):
			by_house[house_id] = []
		by_house[house_id].append(i)

	var chosen: Dictionary[int, bool] = {}
	for house_id in _nearest_houses(spawn_position, GUARANTEED_FOOD_HOUSES):
		var candidates: Array = by_house.get(house_id, [])
		if not candidates.is_empty():
			chosen[int(candidates[_rng.randi_range(0, candidates.size() - 1)])] = true
	var target := clampi(roundi(points.size() * LOOT_FILL), 1, points.size())
	var order: Array[int] = []
	for i in points.size():
		order.append(i)
	_shuffle(order)
	for i in order:
		if chosen.size() >= target:
			break
		chosen[i] = true
	for i in chosen:
		_spawn_food(points[i], FoodData.pick_random(_rng))


func _spawn_food(point: Transform3D, food_id: StringName) -> void:
	var pickup := FoodPickup.new()
	pickup.food_id = food_id
	_loot.add_child(pickup, true)
	pickup.global_transform = point


## Ids of the `count` houses closest to `origin` (horizontal distance).
func _nearest_houses(origin: Vector3, count: int) -> Array[int]:
	var houses: Array[Dictionary] = []
	houses.assign(_world.get_houses())
	var flat_origin := Vector2(origin.x, origin.z)
	houses.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: Vector3 = a.get("center", Vector3.ZERO)
		var cb: Vector3 = b.get("center", Vector3.ZERO)
		return flat_origin.distance_squared_to(Vector2(ca.x, ca.z)) < flat_origin.distance_squared_to(Vector2(cb.x, cb.z)))
	var ids: Array[int] = []
	for i in mini(count, houses.size()):
		ids.append(int(houses[i].get("id", -1)))
	return ids


func _shuffle(values: Array[int]) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap := values[i]
		values[i] = values[j]
		values[j] = swap


## Renders a few frames from every view the run starts with (helicopter cabin,
## the player's eyes with the flashlight, Siren Head, food close-ups) while the
## LOADING curtain is still up, so GL Compatibility compiles those shaders now
## instead of stuttering in the middle of the intro.
func _warm_up_shaders(skip_intro: bool) -> void:
	var props := Node3D.new()
	props.name = "ShaderWarmUp"
	add_child(props)
	var offset := 0.0
	for food_id in FoodData.ALL:
		var pickup := FoodPickup.new()
		pickup.food_id = food_id
		props.add_child(pickup)
		pickup.position = Vector3(offset - 0.3, -0.35, -1.3)
		offset += 0.3
	var probe := Camera3D.new()
	add_child(probe)

	var views: Array[Camera3D] = []
	if not skip_intro:
		views.append(_intro.get_camera())
	views.append(_player.get_camera())
	var siren_head := get_tree().get_first_node_in_group("siren_head") as Node3D
	if siren_head != null:
		var target := siren_head.global_position + Vector3.UP * 7.0
		probe.look_at_from_position(target + Vector3(0.0, 2.0, 26.0), target)
		views.append(probe)

	_player.set_flashlight(true, true)
	for view in views:
		view.make_current()
		props.global_transform = view.global_transform
		for frame in WARMUP_FRAMES:
			await get_tree().process_frame
	props.queue_free()
	probe.queue_free()
	_player.get_camera().make_current()


# --- Run end ---------------------------------------------------------------------------------

func _on_gameplay_started() -> void:
	Audio.play_music(&"music_ambient", 6.0, MUSIC_VOLUME_DB)


func _on_player_died(cause: StringName) -> void:
	Audio.stop_music(1.5)
	Audio.stop_ambience(2.5)
	_fade_out_insects(2.0)
	var delay := STARVATION_SCREEN_DELAY
	if cause == &"siren_head":
		# Hard cut: a burst of static and black before the end screen.
		delay = KILL_SCREEN_DELAY
		Audio.play_2d(&"death_static", 0.0)
		var fx: UIScreenFX = _hud.get_screen_fx()
		fx.flash_black(1.0)
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(_show_death.bind(cause))


func _show_death(cause: StringName) -> void:
	Audio.set_proximity_static(0.0)
	_end_screen.show_death(cause)


func _on_player_won() -> void:
	var rescue := GameRescueSequence.new()
	rescue.name = "RescueSequence"
	add_child(rescue)
	rescue.finished.connect(_on_rescued)
	rescue.play(_world, _player)


func _on_rescued() -> void:
	_fade_out_insects(3.0)
	_end_screen.show_victory()


func _fade_out_insects(duration: float) -> void:
	if _insects == null or not is_instance_valid(_insects):
		return
	var tween := create_tween()
	tween.tween_property(_insects, "volume_db", -60.0, duration)
	tween.tween_callback(Callable(_insects, "stop"))
