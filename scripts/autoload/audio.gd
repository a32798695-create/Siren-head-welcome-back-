extends Node
## Audio autoload ("Audio").
##
## Synthesises the whole sound catalog at startup, one WorkerThreadPool task
## per sound, and caches every result as an AudioStreamWAV resource in
## user://audio_cache/v<SynthCatalog.VERSION>/ so later launches only load
## them. Plays one-shots from reusable player pools, runs crossfading
## music/ambience channels that survive scene changes, layers the hunt music
## by threat level, muffles the buses through their low-pass effects and
## renders Siren Head's proximity static live. Bus volumes belong to Settings
## and are never touched here.
## API contract: docs/ARCHITECTURE.md §6.3.

## Emitted on the main thread whenever more sounds are ready (0..1).
signal generation_progress(fraction: float)
## Emitted once when every sound of the catalog is available.
signal generation_finished

const CACHE_ROOT := "user://audio_cache"
const POOL_2D_SIZE := 16
const POOL_3D_SIZE := 24
## Minimum seconds between two "spotted" stingers.
const STINGER_COOLDOWN := 25.0
const MUFFLE_BUSES: Array[StringName] = [&"Music", &"SFX", &"Ambience"]
const MUFFLE_OPEN_HZ := 20000.0
const MUFFLE_CLOSED_HZ := 420.0
## Pause muffling strength (0..1).
const PAUSE_MUFFLE := 0.85
## Threat range over which music_chase fades in over music_ambient.
const CHASE_IN := 0.55
const CHASE_FULL := 0.9

var _ids: Array[StringName] = []
var _results: Array[AudioStreamWAV] = []
var _results_mutex := Mutex.new()
var _pending: Dictionary = {}
var _streams: Dictionary = {}
var _done_weight: float = 0.0
var _total_weight: float = 0.0
var _progress: float = 0.0
var _ready_flag: bool = false
var _generation_started_usec: int = 0
var _generation_ms: float = 0.0

var _free_2d: Array[AudioStreamPlayer] = []
var _busy_2d: Array[AudioStreamPlayer] = []
var _free_3d: Array[AudioStreamPlayer3D] = []
var _busy_3d: Array[AudioStreamPlayer3D] = []
var _sweep_timer: float = 0.0

var _music: SynthChannel
var _ambience: SynthChannel
var _chase: SynthChannel
var _static: SynthStaticGenerator
var _wanted_music: Dictionary = {}
var _wanted_ambience: Dictionary = {}
var _pending_emitters: Array[Dictionary] = []

var _threat_target: float = 0.0
var _threat: float = 0.0
var _chase_quiet_time: float = 0.0
var _paused: bool = false
var _external_muffle: float = 0.0
var _muffle: float = 0.0
var _applied_muffle: float = -1.0
var _muffle_effects: Array[AudioEffectLowPassFilter] = []
var _muffle_bus_indices := PackedInt32Array()
var _muffle_effect_indices := PackedInt32Array()
var _proximity: float = 0.0
var _last_stinger_msec: int = -1000000


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_music = _make_channel(&"Music", "MusicChannel")
	_ambience = _make_channel(&"Ambience", "AmbienceChannel")
	_chase = _make_channel(&"Music", "ChaseLayer")
	_static = SynthStaticGenerator.new()
	_static.name = "ProximityStatic"
	_static.bus = &"SFX"
	add_child(_static)
	_build_pools()
	_find_muffle_effects()
	Events.threat_level_changed.connect(set_threat_level)
	Events.game_paused.connect(_on_game_paused)
	Events.siren_head_seen.connect(_on_siren_head_seen)
	Events.player_died.connect(_on_run_ended.unbind(1))
	Events.player_won.connect(_on_run_ended)
	_start_generation()


func _exit_tree() -> void:
	# Never leave synthesis tasks running behind a freed autoload.
	for task_id: int in _pending:
		WorkerThreadPool.wait_for_task_completion(task_id)
	_pending.clear()


func _process(delta: float) -> void:
	if not _ready_flag:
		_poll_generation()
	_update_threat(delta)
	_update_muffle(delta)
	_static.set_amount(0.0 if _paused else _proximity)
	_sweep_timer -= delta
	if _sweep_timer <= 0.0:
		_sweep_timer = 0.5
		_sweep_pools()


# --- Public API (docs/ARCHITECTURE.md §6.3) -----------------------------------------

## True once every catalog sound is synthesised or loaded from the cache.
func is_ready() -> bool:
	return _ready_flag


## Generation/loading progress 0..1.
func get_progress() -> float:
	return _progress


## True if `id` is a catalog sound (it may still be generating).
func has_sound(id: StringName) -> bool:
	return SynthCatalog.has(id)


## The stream for `id`, or null if unknown or not generated yet.
func get_stream(id: StringName) -> AudioStream:
	return _streams.get(id, null) as AudioStream


## Plays a non-positional one-shot. The returned player comes from a pool and
## is only valid while it plays; it returns to the pool when finished.
func play_2d(id: StringName, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"SFX") -> AudioStreamPlayer:
	var player := _take_2d()
	player.stream = get_stream(id)
	player.bus = bus
	player.volume_db = volume_db
	player.pitch_scale = maxf(pitch, 0.05)
	player.process_mode = Node.PROCESS_MODE_ALWAYS if bus == &"UI" else Node.PROCESS_MODE_PAUSABLE
	if player.stream != null:
		player.play()
	return player


## Plays a positional one-shot at `position`. Attenuation scales with
## `max_distance`: unit size max_distance / 11 (about -21 dB at the edge),
## stronger distance muffling for long-range sounds, and a soft fade near the
## edge so nothing pops in or out. Pooled like play_2d().
func play_3d(id: StringName, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0, max_distance: float = 120.0, bus: StringName = &"SFX") -> AudioStreamPlayer3D:
	var player := _take_3d()
	player.stream = get_stream(id)
	_configure_3d(player, volume_db + _edge_fade_db(position, max_distance), max_distance, bus)
	player.pitch_scale = maxf(pitch, 0.05)
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.global_position = position
	if player.stream != null:
		player.play()
	return player


## Creates a positional player owned by `parent` (freed with it). Looped
## catalog streams loop forever; with `autoplay` it starts on entering the tree.
func create_3d_emitter(id: StringName, parent: Node3D, autoplay: bool = true, volume_db: float = 0.0, max_distance: float = 120.0, bus: StringName = &"SFX") -> AudioStreamPlayer3D:
	if parent == null:
		push_error("Audio.create_3d_emitter: parent is null")
		return null
	var player := AudioStreamPlayer3D.new()
	player.stream = get_stream(id)
	_configure_3d(player, volume_db, max_distance, bus)
	player.autoplay = autoplay
	if player.stream == null and has_sound(id):
		_pending_emitters.append({"player": weakref(player), "id": id, "autoplay": autoplay})
	parent.add_child(player)
	return player


## Creates a non-positional player owned by `parent` (freed with it).
func create_2d_emitter(id: StringName, parent: Node, autoplay: bool = true, volume_db: float = 0.0, bus: StringName = &"SFX") -> AudioStreamPlayer:
	if parent == null:
		push_error("Audio.create_2d_emitter: parent is null")
		return null
	var player := AudioStreamPlayer.new()
	player.stream = get_stream(id)
	player.bus = bus
	player.volume_db = volume_db
	player.autoplay = autoplay
	if player.stream == null and has_sound(id):
		_pending_emitters.append({"player": weakref(player), "id": id, "autoplay": autoplay})
	parent.add_child(player)
	return player


## Crossfades the music channel to `id`. Requests made before generation
## finishes start as soon as the sounds are ready.
func play_music(id: StringName, fade_time: float = 2.0, volume_db: float = 0.0) -> void:
	if not _ready_flag:
		_wanted_music = {"id": id, "fade": fade_time, "db": volume_db}
		return
	_music.play(id, get_stream(id), fade_time, volume_db)


func stop_music(fade_time: float = 2.0) -> void:
	_wanted_music.clear()
	_music.stop(fade_time)
	_chase.stop(fade_time)


## Crossfades the ambience channel to `id` (same rules as play_music()).
func play_ambience(id: StringName, fade_time: float = 2.0, volume_db: float = 0.0) -> void:
	if not _ready_flag:
		_wanted_ambience = {"id": id, "fade": fade_time, "db": volume_db}
		return
	_ambience.play(id, get_stream(id), fade_time, volume_db)


func stop_ambience(fade_time: float = 2.0) -> void:
	_wanted_ambience.clear()
	_ambience.stop(fade_time)


## Fades out music, ambience, the hunt layer, the proximity static and every
## pooled one-shot.
func stop_all(fade_time: float = 0.5) -> void:
	stop_music(fade_time)
	stop_ambience(fade_time)
	_threat_target = 0.0
	_proximity = 0.0
	for player: AudioStreamPlayer in _busy_2d:
		_fade_out_player(player, fade_time)
	for player: AudioStreamPlayer3D in _busy_3d:
		_fade_out_player(player, fade_time)


## Danger 0..1: fades music_chase in over music_ambient (also driven by
## Events.threat_level_changed).
func set_threat_level(level: float) -> void:
	_threat_target = clampf(level, 0.0, 1.0)


## Low-pass muffling of the Music/SFX/Ambience buses (pause menu, impacts).
func set_muffled(muffled: bool, amount: float = 1.0) -> void:
	_external_muffle = clampf(amount, 0.0, 1.0) if muffled else 0.0


## Live radio static 0..1 (Siren Head proximity). Eased internally.
func set_proximity_static(amount: float) -> void:
	_proximity = clampf(amount, 0.0, 1.0)


## Plays a UI sound on the UI bus (works while the game is paused).
func play_ui(id: StringName = &"ui_click") -> void:
	play_2d(id, -2.0, randf_range(0.97, 1.03), &"UI")


# --- Generation and cache -------------------------------------------------------------

## Loads every cached sound (a few milliseconds for the whole catalog) and
## queues one worker task per sound that still has to be synthesised. The
## tasks are high priority: low-priority tasks only get a fraction of the
## pool (threading/worker_pool/low_priority_thread_ratio) and would run the
## first-launch synthesis almost serially.
func _start_generation() -> void:
	_generation_started_usec = Time.get_ticks_usec()
	_ids = SynthCatalog.ids()
	_results.resize(_ids.size())
	DirAccess.make_dir_recursive_absolute(_cache_dir())
	_remove_stale_caches()
	for i in _ids.size():
		var id: StringName = _ids[i]
		_total_weight += SynthCatalog.weight(id)
		var cached: AudioStreamWAV = _load_cached(id)
		if cached != null:
			_streams[id] = cached
			_done_weight += SynthCatalog.weight(id)
			continue
		var task_id: int = WorkerThreadPool.add_task(_produce.bind(i), true, "Synthesise %s" % id)
		_pending[task_id] = i
	_progress = clampf(_done_weight / maxf(_total_weight, 0.001), 0.0, 1.0 if _pending.is_empty() else 0.999)


## The cached stream for `id`, or null when missing or unreadable.
func _load_cached(id: StringName) -> AudioStreamWAV:
	var path: String = _cache_path(id)
	if not FileAccess.file_exists(path):
		return null
	var stream := ResourceLoader.load(path, "AudioStreamWAV", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
	if stream == null or stream.data.is_empty():
		return null
	return stream


## Worker-thread task: synthesises sound `index` and writes it to the cache
## (via a temporary file renamed into place, so an interrupted write never
## leaves a broken cache entry).
func _produce(index: int) -> void:
	var id: StringName = _ids[index]
	var stream: AudioStreamWAV = SynthCatalog.build(id)
	if stream != null:
		var path: String = _cache_path(id)
		var temp_path: String = path.get_basename() + ".part.res"
		if ResourceSaver.save(stream, temp_path) == OK:
			DirAccess.rename_absolute(temp_path, path)
	_results_mutex.lock()
	_results[index] = stream
	_results_mutex.unlock()


func _poll_generation() -> void:
	if _pending.is_empty():
		_progress = 1.0
		generation_progress.emit(_progress)
		_finish_generation()
		return
	var finished: Array[int] = []
	for task_id: int in _pending:
		if WorkerThreadPool.is_task_completed(task_id):
			finished.append(task_id)
	if finished.is_empty():
		return
	for task_id in finished:
		WorkerThreadPool.wait_for_task_completion(task_id)
		var index: int = _pending[task_id]
		_pending.erase(task_id)
		_results_mutex.lock()
		var stream: AudioStreamWAV = _results[index]
		_results_mutex.unlock()
		if stream != null:
			_streams[_ids[index]] = stream
		else:
			push_error("Audio: could not synthesise '%s'" % _ids[index])
		_done_weight += SynthCatalog.weight(_ids[index])
	_progress = 1.0 if _pending.is_empty() else clampf(_done_weight / maxf(_total_weight, 0.001), 0.0, 0.999)
	generation_progress.emit(_progress)
	if _pending.is_empty():
		_finish_generation()


func _finish_generation() -> void:
	_ready_flag = true
	_generation_ms = (Time.get_ticks_usec() - _generation_started_usec) / 1000.0
	for entry: Dictionary in _pending_emitters:
		var player: Variant = (entry["player"] as WeakRef).get_ref()
		if player == null:
			continue
		player.stream = get_stream(entry["id"])
		if entry["autoplay"] and player.is_inside_tree() and not player.playing:
			player.play()
	_pending_emitters.clear()
	if not _wanted_music.is_empty():
		play_music(_wanted_music["id"], _wanted_music["fade"], _wanted_music["db"])
		_wanted_music.clear()
	if not _wanted_ambience.is_empty():
		play_ambience(_wanted_ambience["id"], _wanted_ambience["fade"], _wanted_ambience["db"])
		_wanted_ambience.clear()
	generation_finished.emit()


func _cache_dir() -> String:
	return "%s/v%d" % [CACHE_ROOT, SynthCatalog.VERSION]


func _cache_path(id: StringName) -> String:
	return "%s/%s.res" % [_cache_dir(), id]


## Deletes cache folders written by older recipe versions.
func _remove_stale_caches() -> void:
	var root := DirAccess.open(CACHE_ROOT)
	if root == null:
		return
	var current: String = "v%d" % SynthCatalog.VERSION
	for folder in root.get_directories():
		if folder == current:
			continue
		var path: String = CACHE_ROOT.path_join(folder)
		var dir := DirAccess.open(path)
		if dir == null:
			continue
		for file in dir.get_files():
			dir.remove(file)
		root.remove(folder)


# --- Players ----------------------------------------------------------------------

func _make_channel(bus: StringName, channel_name: String) -> SynthChannel:
	var channel := SynthChannel.new()
	channel.name = channel_name
	add_child(channel)
	channel.setup(bus)
	return channel


func _build_pools() -> void:
	var holder_2d := Node.new()
	holder_2d.name = "OneShots2D"
	add_child(holder_2d)
	var holder_3d := Node.new()
	holder_3d.name = "OneShots3D"
	add_child(holder_3d)
	for k in POOL_2D_SIZE:
		var player := AudioStreamPlayer.new()
		player.finished.connect(_release_2d.bind(player))
		holder_2d.add_child(player)
		_free_2d.append(player)
	for k in POOL_3D_SIZE:
		var player_3d := AudioStreamPlayer3D.new()
		player_3d.finished.connect(_release_3d.bind(player_3d))
		holder_3d.add_child(player_3d)
		_free_3d.append(player_3d)


## The least recently used free 2D player (so a stale reference held by a
## caller is unlikely to touch a new sound), stealing the oldest busy one
## when the pool is exhausted.
func _take_2d() -> AudioStreamPlayer:
	var player: AudioStreamPlayer
	if _free_2d.is_empty():
		player = _busy_2d.pop_front()
		player.stop()
	else:
		player = _free_2d.pop_front()
	_kill_fade(player)
	_busy_2d.append(player)
	return player


func _take_3d() -> AudioStreamPlayer3D:
	var player: AudioStreamPlayer3D
	if _free_3d.is_empty():
		player = _busy_3d.pop_front()
		player.stop()
	else:
		player = _free_3d.pop_front()
	_kill_fade(player)
	_busy_3d.append(player)
	return player


func _release_2d(player: AudioStreamPlayer) -> void:
	var index: int = _busy_2d.find(player)
	if index >= 0:
		_busy_2d.remove_at(index)
		_free_2d.append(player)


func _release_3d(player: AudioStreamPlayer3D) -> void:
	var index: int = _busy_3d.find(player)
	if index >= 0:
		_busy_3d.remove_at(index)
		_free_3d.append(player)


## Returns players that were stopped externally (no `finished`) to the pools.
func _sweep_pools() -> void:
	for k in range(_busy_2d.size() - 1, -1, -1):
		var player := _busy_2d[k]
		if not player.playing and not player.stream_paused:
			_release_2d(player)
	for k in range(_busy_3d.size() - 1, -1, -1):
		var player_3d := _busy_3d[k]
		if not player_3d.playing and not player_3d.stream_paused:
			_release_3d(player_3d)


func _configure_3d(player: AudioStreamPlayer3D, volume_db: float, max_distance: float, bus: StringName) -> void:
	var reach: float = maxf(max_distance, 1.0)
	player.bus = bus
	player.volume_db = volume_db
	player.max_distance = reach
	player.unit_size = clampf(reach / 11.0, 1.0, 30.0)
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.max_db = 3.0
	player.attenuation_filter_db = -24.0
	if reach >= 150.0:
		player.attenuation_filter_cutoff_hz = 2400.0
	elif reach >= 60.0:
		player.attenuation_filter_cutoff_hz = 4000.0
	else:
		player.attenuation_filter_cutoff_hz = 7000.0
	player.panning_strength = 1.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED


## Extra attenuation (dB) for a one-shot started near the edge of its range.
func _edge_fade_db(position: Vector3, max_distance: float) -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0.0
	var d: float = camera.global_position.distance_to(position)
	var fade: float = 1.0 - smoothstep(0.75 * max_distance, max_distance, d)
	return linear_to_db(maxf(fade, 0.001))


func _fade_out_player(player: Node, fade_time: float) -> void:
	if fade_time <= 0.01:
		player.call(&"stop")
		return
	_kill_fade(player)
	var tween := player.create_tween()
	tween.tween_property(player, "volume_db", -60.0, fade_time)
	tween.tween_callback(Callable(player, &"stop"))
	player.set_meta(&"fade_tween", tween)


func _kill_fade(player: Node) -> void:
	if player.has_meta(&"fade_tween"):
		var tween: Tween = player.get_meta(&"fade_tween")
		if tween != null and tween.is_valid():
			tween.kill()
		player.remove_meta(&"fade_tween")


# --- Mixing logic --------------------------------------------------------------------

## Eases the threat level and layers music_chase over music_ambient.
func _update_threat(delta: float) -> void:
	var speed: float = 2.5 if _threat_target > _threat else 0.4
	_threat += (_threat_target - _threat) * (1.0 - exp(-speed * delta))
	var layered: bool = _ready_flag and _music.current_id() == &"music_ambient"
	var chase_mix: float = smoothstep(CHASE_IN, CHASE_FULL, _threat) if layered else 0.0
	if chase_mix > 0.01:
		_chase_quiet_time = 0.0
		if _chase.current_id() != &"music_chase":
			_chase.play(&"music_chase", get_stream(&"music_chase"), 0.6, 0.0)
	elif _chase.current_id() != &"":
		_chase_quiet_time += delta
		if _chase_quiet_time > 4.0:
			_chase.stop(1.5)
	_chase.duck = chase_mix
	_music.duck = 1.0 - 0.6 * chase_mix


func _update_muffle(delta: float) -> void:
	var target: float = maxf(_external_muffle, PAUSE_MUFFLE if _paused else 0.0)
	_muffle = move_toward(_muffle, target, delta * 3.0)
	if absf(_muffle - _applied_muffle) < 0.001:
		return
	_applied_muffle = _muffle
	var enabled: bool = _muffle > 0.002
	var cutoff: float = MUFFLE_OPEN_HZ * pow(MUFFLE_CLOSED_HZ / MUFFLE_OPEN_HZ, _muffle)
	for k in _muffle_effects.size():
		_muffle_effects[k].cutoff_hz = cutoff
		if AudioServer.is_bus_effect_enabled(_muffle_bus_indices[k], _muffle_effect_indices[k]) != enabled:
			AudioServer.set_bus_effect_enabled(_muffle_bus_indices[k], _muffle_effect_indices[k], enabled)


## Locates (or adds) the muffle low-pass on each muffled bus.
func _find_muffle_effects() -> void:
	for bus in MUFFLE_BUSES:
		var bus_index: int = AudioServer.get_bus_index(bus)
		if bus_index < 0:
			continue
		var effect_index: int = -1
		for e in AudioServer.get_bus_effect_count(bus_index):
			if AudioServer.get_bus_effect(bus_index, e) is AudioEffectLowPassFilter:
				effect_index = e
				break
		if effect_index < 0:
			AudioServer.add_bus_effect(bus_index, AudioEffectLowPassFilter.new(), 0)
			effect_index = 0
		var effect := AudioServer.get_bus_effect(bus_index, effect_index) as AudioEffectLowPassFilter
		effect.cutoff_hz = MUFFLE_OPEN_HZ
		AudioServer.set_bus_effect_enabled(bus_index, effect_index, false)
		_muffle_effects.append(effect)
		_muffle_bus_indices.append(bus_index)
		_muffle_effect_indices.append(effect_index)


# --- Event handlers -----------------------------------------------------------------

func _on_game_paused(paused: bool) -> void:
	_paused = paused


## Rate-limited stinger the moment the player spots Siren Head (not mid-hunt,
## where the scream already does that job).
func _on_siren_head_seen(is_seen: bool) -> void:
	if not is_seen or not _ready_flag or _threat > 0.92:
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_stinger_msec < int(STINGER_COOLDOWN * 1000.0):
		return
	_last_stinger_msec = now
	play_2d(&"stinger", -3.0, 1.0, &"Music")


func _on_run_ended() -> void:
	_threat_target = 0.0
	_proximity = 0.0
