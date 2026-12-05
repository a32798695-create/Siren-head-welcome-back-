# Siren Head: Welcome Back — Architecture & Module Contract

This document is the single source of truth for how the game is put together.
Four modules are developed in parallel by four specialists; they only meet
through the interfaces below. **If code and this document disagree, the code
is wrong.**

## 1. Target platform and engine constraints

* **Engine:** Godot **4.7** (validated against 4.7.1-stable), GDScript only.
* **Primary target:** **Android** phones (arm64, OpenGL ES 3.0+), landscape.
  Desktop (keyboard/mouse/gamepad) also works for development.
* **Renderer:** `gl_compatibility` on every platform (`project.godot` sets both
  `rendering_method` and `rendering_method.mobile`). Measured on 4.7.1:
  * Works: SSAO, glow, depth/height fog, tonemapping (Filmic/ACES/AgX),
    directional + spot + omni shadows, MSAA, 3D render scale, sky shaders,
    `MultiMeshInstance3D`, `visibility_range_*`, `CPUParticles3D`.
  * **Does not exist in this renderer:** volumetric fog / `FogVolume` /
    `FogMaterial`, SSIL, SSR, SDFGI, VoxelGI, compute shaders. Do not use them.
    Atmospheric fog is built from `Environment` depth + height fog plus our own
    shader-driven ground-fog layers.
  * Lights are multi-pass per object: keep **≤ 4 lights touching any mesh**.
    `rendering/limits/opengl/max_lights_per_object` stays at the default 8.
  * Avoid `hint_screen_texture` / `hint_depth_texture` except where a feature
    truly needs it (each use forces a framebuffer copy on phones).
* **Physics:** Jolt (`physics/3d/physics_engine="Jolt Physics"`).
* **Display:** base UI size 1280×720, stretch `canvas_items` / `expand`,
  orientation sensor-landscape. Honour `DisplayServer.get_display_safe_area()`
  for notches/cut-outs.
* **Android lifecycle:** `application/config/quit_on_go_back=false`. The back
  button arrives as `NOTIFICATION_WM_GO_BACK_REQUEST` and must open/close the
  pause menu (or close a sub-panel). `NOTIFICATION_APPLICATION_PAUSED` and
  `NOTIFICATION_APPLICATION_FOCUS_OUT` auto-pause gameplay.

## 2. Conventions

* Units: metres, seconds, radians in code (degrees only in the inspector).
* **Y is up. Every model and every "facing" transform looks along -Z**
  (Godot's `look_at` convention). Model origins sit on the ground at the
  feet/skids unless stated otherwise.
* Static typing everywhere inside a module. Tabs for indentation.
* **No placeholders, no TODO/FIXME, no "simplified for now".** Every file ships
  complete.
* Everything visual and audible is **procedural**: meshes from
  `SurfaceTool`/`ArrayMesh`, textures from `FastNoiseLite`/`NoiseTexture2D`
  or shader math, audio from sample synthesis. The project contains no
  imported image/audio/model assets (the only file asset is `icon.svg`).
* **Cross-module coupling rules** (prevents parse errors and spaghetti):
  1. Never use another module's `class_name` as a type annotation, and never
     `preload()` another module's file. Load other modules' scenes/scripts at
     runtime with `load("res://...")`, or instance them from your own `.tscn`
     via `ext_resource`.
  2. Hold references to other modules' nodes in **untyped** variables
     (`var _world = null`) and call the contract methods listed here.
  3. Find nodes through groups: `"player"`, `"world"`, `"siren_head"`,
     `"helicopter"`, `"interactable"`.
  4. The autoloads `Events`, `Settings`, `Audio`, `Game` may be called directly
     but **only through the methods/properties listed in this document**.
  5. No `class_name` on autoload scripts.
* `class_name` namespaces per module (avoid collisions):
  Models → `SirenHeadModel`, `HelicopterModel`, `SoldierModel`, `FPArms`,
  `FoodModels`, helpers prefixed `Model…`. World → `ForestWorld`,
  `MenuBackdrop`, `HouseDoor`, `FlickerLight`, helpers prefixed `World…`.
  Gameplay → `Player`, `GameLevel`, `HelicopterIntro`, `FoodPickup`,
  `FoodData`, helpers prefixed `Game…`/`UI…`. AI/Audio → `SirenHeadAI`,
  helpers prefixed `AI…` / `Synth…`.

## 3. Physics layers and groups

| Layer | Name | Used by |
|---|---|---|
| 1 | `world` | terrain, tree trunks, house walls/floors/roofs, doors, large props |
| 2 | `player` | the player's `CharacterBody3D` |
| 3 | `enemy` | reserved for Siren Head (it has no blocking body) |
| 4 | `interactable` | food pickups (Area3D), doors (also on layer 1) |
| 5 | `trigger` | house interior `Area3D`s (mask = layer 2) |

* Player body: layer 2, mask 1. Interaction ray: mask 1|4, `collide_with_areas = true`
  (walls block interacting through walls).
* Line-of-sight checks (AI ↔ player): ray mask 1 (trunks, houses, terrain block sight).

| Group | Member |
|---|---|
| `player` | Player root (`CharacterBody3D`) |
| `world` | `ForestWorld` root (only in the game scene) |
| `siren_head` | `SirenHeadAI` root |
| `helicopter` | every `HelicopterModel` root (added by the model itself) |
| `interactable` | anything the player can use (see §8.3) |

## 4. File and folder ownership

Only the owner edits a file. Need a change in someone else's file? Report it.

| Owner | Paths |
|---|---|
| Architect | `project.godot`, `export_presets.cfg`, `icon.svg`, `scripts/autoload/events.gd`, `docs/`, `README.md`, dotfiles |
| **M1 Models & Animation** | `scenes/models/`, `scripts/models/`, `shaders/models/` |
| **M2 World, Shaders & Graphics** | `scenes/world/`, `scripts/world/`, `shaders/world/`, `scripts/autoload/settings.gd` |
| **M3 Gameplay, Cutscene & UI** | `scenes/boot.tscn`, `scenes/main_menu.tscn`, `scenes/game.tscn`, `scenes/player/`, `scenes/cutscene/`, `scenes/ui/`, `scripts/player/`, `scripts/game/`, `scripts/ui/`, `scripts/cutscene/`, `scripts/items/`, `shaders/ui/`, `scripts/autoload/game.gd` |
| **M4 AI & Procedural Audio** | `scenes/ai/`, `scripts/ai/`, `audio_gen/` (incl. `audio_gen/bus_layout.tres`), `scripts/autoload/audio.gd` |

## 5. Scene graph overview

```
boot.tscn (M3)          → waits for Audio.is_ready() → main_menu.tscn
main_menu.tscn (M3)
├─ Backdrop      = scenes/world/menu_backdrop.tscn (M2)
├─ SirenHead     = scenes/models/siren_head_model.tscn (M1)  ~15 m away, idle sway
├─ Camera3D      (slow drift)
└─ UI CanvasLayer (title, PLAY, SETTINGS → settings_panel.tscn)
game.tscn (M3)  root "Level" (GameLevel)
├─ World         = scenes/world/forest_world.tscn (M2)
├─ Player        = scenes/player/player.tscn (M3)
├─ SirenHead     = scenes/ai/siren_head.tscn (M4) → instances siren_head_model.tscn (M1)
├─ IntroCutscene = scenes/cutscene/helicopter_intro.tscn (M3) → helicopter.tscn + soldier.tscn (M1)
├─ Loot          (Node3D; FoodPickups spawned at world loot points)
└─ UI            (HUD, TouchControls, PauseMenu, EndScreen)
```

`run/main_scene` is `res://scenes/boot.tscn`.

## 6. Autoload APIs

### 6.1 `Events` (Architect) — `scripts/autoload/events.gd`
Signal bus; see the file for the full documented list. Summary:

| Signal | Emitted by | Typical listeners |
|---|---|---|
| `intro_started()` | M3 intro cutscene | M4 AI (place Siren Head at reveal point) |
| `gameplay_started()` | M3 `Game.begin_gameplay()` | M4 AI, M3 HUD |
| `survival_tick(elapsed, remaining)` | M3 `Game` (1 Hz) | M3 HUD, M4 AI director |
| `game_paused(paused)` | M3 `Game` | M4 Audio (muffle), M3 UI |
| `player_died(cause)` / `player_won()` | M3 `Game` | everyone |
| `hunger_changed` / `health_changed` / `stamina_changed` (value, max) | M3 Player | M3 HUD |
| `inventory_changed(food_ids)` / `food_eaten(food_id, amount)` | M3 Player | M3 HUD/TouchControls |
| `interact_prompt_changed(text)` | M3 Player | M3 HUD |
| `noise_emitted(position, loudness)` | M3 Player, M2 doors | M4 AI hearing |
| `flashlight_toggled(on)` | M3 Player | M4 AI (visibility), M3 HUD |
| `player_entered_house(id)` / `player_exited_house(id)` | M2 house interior areas | M3 Player, M4 AI |
| `siren_head_state_changed(state)` | M4 AI | M3 HUD/FX, M4 Audio |
| `siren_head_seen(is_seen)` | M4 AI | M4 Audio (stinger), M3 screen FX |
| `siren_head_footstep(position, intensity)` | M4 AI | M3 (vibration) |
| `threat_level_changed(level 0..1)` | M4 AI | M4 Audio music, M3 screen FX |
| `camera_shake(intensity, duration)` | M4 AI (footsteps), M3 cutscene | M3 Player camera |
| `kill_sequence_started(killer)` | M4 AI | M3 Player/HUD |
| `graphics_settings_changed(config)` | M2 `Settings` | M2 world/backdrop, M3 player (flashlight shadows, camera far) |
| `audio_settings_changed()` / `controls_settings_changed()` | M2 `Settings` | M4 Audio / M3 Player+TouchControls |

### 6.2 `Settings` (M2) — `scripts/autoload/settings.gd`
Persists to `user://settings.cfg`. Applies global render settings itself and
broadcasts `Events.graphics_settings_changed(get_graphics_config())`.

```gdscript
enum Quality { LOW, MEDIUM, HIGH, ULTRA }
const QUALITY_NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra"]
var quality: int                    # Quality value; first launch: MEDIUM on Android, HIGH on desktop
var look_sensitivity: float         # 0.2 .. 3.0 multiplier, default 1.0
var invert_y: bool                  # default false
var touch_controls_mode: int        # 0 = auto, 1 = always on, 2 = off
var vibration_enabled: bool         # default true
func set_quality(q: int) -> void                     # applies instantly, saves, emits signal
func get_graphics_config() -> Dictionary             # resolved values, see §10
func set_bus_volume(bus: StringName, linear: float) -> void   # &"Master", &"Music", &"SFX", &"Ambience"; 0..1; saves; emits audio_settings_changed
func get_bus_volume(bus: StringName) -> float
func set_look_sensitivity(v: float) -> void          # saves; emits controls_settings_changed
func set_invert_y(v: bool) -> void
func set_touch_controls_mode(mode: int) -> void
func set_vibration_enabled(v: bool) -> void
func use_touch_controls() -> bool                    # resolves "auto": true on Android/iOS or when a touchscreen is present
func vibrate(duration_ms: int, amplitude: float = -1.0) -> void   # Input.vibrate_handheld if enabled
func save_settings() -> void
func load_settings() -> void
```
Applied globally by `Settings`: root viewport `scaling_3d_scale`, `msaa_3d`,
`screen_space_aa`, `positional_shadow_atlas_size`,
`RenderingServer.directional_shadow_atlas_set_size()`, `Engine.max_fps`.
Everything scene-local (environment glow/SSAO/fog, tree draw distance, fog
layers, light shadows, camera far) is applied by the nodes that own it when
they receive `graphics_settings_changed` (and once in `_ready()` from
`Settings.get_graphics_config()`).

### 6.3 `Audio` (M4) — `scripts/autoload/audio.gd`
All sounds are synthesised at runtime (no audio files) and cached as
`AudioStreamWAV` resources under `user://audio_cache/` (versioned) so later
launches start instantly. Generation runs on worker threads at startup.

```gdscript
signal generation_progress(fraction: float)
signal generation_finished
func is_ready() -> bool
func get_progress() -> float                                     # 0..1
func has_sound(id: StringName) -> bool
func get_stream(id: StringName) -> AudioStream                   # null if unknown / not ready
func play_2d(id: StringName, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"SFX") -> AudioStreamPlayer
func play_3d(id: StringName, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0, max_distance: float = 120.0, bus: StringName = &"SFX") -> AudioStreamPlayer3D
func create_3d_emitter(id: StringName, parent: Node3D, autoplay: bool = true, volume_db: float = 0.0, max_distance: float = 120.0, bus: StringName = &"SFX") -> AudioStreamPlayer3D
func create_2d_emitter(id: StringName, parent: Node, autoplay: bool = true, volume_db: float = 0.0, bus: StringName = &"SFX") -> AudioStreamPlayer
func play_music(id: StringName, fade_time: float = 2.0, volume_db: float = 0.0) -> void
func stop_music(fade_time: float = 2.0) -> void
func play_ambience(id: StringName, fade_time: float = 2.0, volume_db: float = 0.0) -> void
func stop_ambience(fade_time: float = 2.0) -> void
func stop_all(fade_time: float = 0.5) -> void
func set_threat_level(level: float) -> void                       # 0..1 (also driven by Events.threat_level_changed)
func set_muffled(muffled: bool, amount: float = 1.0) -> void      # low-pass on SFX/Ambience/Music (pause, impact)
func set_proximity_static(amount: float) -> void                  # 0..1 live AudioStreamGenerator radio static
func play_ui(id: StringName = &"ui_click") -> void
```
* One-shot players free themselves when finished. Emitters belong to `parent`.
* Music/ambience players live in the autoload (`process_mode = ALWAYS`) and
  survive scene changes. Ambience/music crossfade on change.
* Buses (`audio_gen/bus_layout.tres`): `Master` → `Music`, `SFX`, `Ambience`, `UI`.

#### Sound catalog (M4 must provide every id; others use only these)
| id | kind | description |
|---|---|---|
| `wind_loop` | loop | night forest wind with slow gusts and faint whistles |
| `night_insects_loop` | loop | sparse crickets/insects bed, very quiet |
| `heli_interior_loop` | loop | inside a military helicopter: rotor beat, turbine whine, cabin rattle (loud) |
| `heli_rotor_loop` | loop | exterior helicopter for fly-by/fly-away/rescue |
| `siren_static_loop` | loop | radio static hiss + crackle (menu + proximity bed) |
| `light_buzz_loop` | loop | failing light bulb electrical hum |
| `breath_loop` | loop | heavy exhausted breathing |
| `music_menu` | loop | ominous slow menu drone |
| `music_ambient` | loop | dark ambient gameplay drone |
| `music_chase` | loop | tense pulsing hunt layer |
| `siren_wail` | one-shot ~8 s | civil-defence siren wail (rising/falling), huge and echoing |
| `siren_warble` | one-shot ~6 s | fast warbling alarm tone |
| `siren_broadcast` | one-shot ~8 s | emergency dual-tone, garbled voice-like formants, static, distortion |
| `siren_scream` | one-shot ~3 s | overdriven siren shriek (hunt start, jumpscare) |
| `footstep_boom` | one-shot ~2.5 s | heavy bass-boosted "BOOM" with sub rumble and echo |
| `crawl_thump` | one-shot ~0.7 s | fast heavy limb impact for the quadruped sprint |
| `body_drop` | one-shot ~1.5 s | Siren Head dropping onto all fours (thud + creak) |
| `heli_push_whoosh` | one-shot ~1 s | shove + rush of air at the open door |
| `fall_wind_rush` | one-shot ~3 s | air rushing past while falling |
| `impact_thud` | one-shot ~2 s | heavy body hitting the forest floor |
| `tinnitus` | one-shot ~3 s | high ringing after the impact, fading |
| `player_step_dirt` | one-shot ~0.3 s | footstep on soil/needles (use pitch variation) |
| `player_step_wood` | one-shot ~0.3 s | footstep on old floorboards |
| `apple_bite` | one-shot ~0.4 s | crisp crunch |
| `chew` | one-shot ~1 s | chewing |
| `swallow` | one-shot ~0.5 s | gulp |
| `can_open` | one-shot ~0.6 s | tin can pull-tab pop |
| `wrapper_rustle` | one-shot ~0.8 s | ration wrapper tear/rustle |
| `pickup` | one-shot ~0.3 s | item picked up |
| `door_open` | one-shot ~1.4 s | creaking wooden door |
| `door_close` | one-shot ~0.8 s | door knock/thud closing |
| `flashlight_click` | one-shot ~0.12 s | switch click |
| `heartbeat` | one-shot ~0.9 s | lub-dub |
| `stinger` | one-shot ~3.5 s | dissonant horror hit when Siren Head is spotted |
| `death_static` | one-shot ~2.5 s | violent static burst for game over |
| `victory` | one-shot ~5 s | rescue/relief swell |
| `twig_snap` | one-shot ~0.4 s | twig cracking somewhere in the dark |
| `owl_hoot` | one-shot ~1.5 s | distant owl |
| `distant_metal` | one-shot ~3 s | eerie distant metallic groan |
| `ui_click` | one-shot ~0.08 s | menu click |

### 6.4 `Game` (M3) — `scripts/autoload/game.gd`
```gdscript
const SURVIVAL_TIME := 480.0
enum State { BOOT, MENU, LOADING, INTRO, PLAYING, DEAD, WON }
var state: int
var elapsed: float                 # gameplay seconds; advances only in PLAYING and not paused
func goto_main_menu() -> void
func start_new_game(skip_intro: bool = false) -> void   # loads scenes/game.tscn
func begin_gameplay() -> void      # called by the intro cutscene when control passes to the player
func get_remaining_time() -> float
func is_playing() -> bool          # state == PLAYING
func is_paused() -> bool
func set_paused(paused: bool) -> void
func trigger_death(cause: StringName) -> void    # &"starvation" | &"siren_head"
func trigger_victory() -> void
func get_aggression() -> float     # 0..1 director curve over the 8 minutes (see §9.3)
func should_skip_intro() -> bool
```

## 7. Models module (M1) — APIs

All roots build their meshes in `_ready()` (procedurally) and face **-Z**.

### 7.1 `SirenHeadModel` — `scenes/models/siren_head_model.tscn` (root `Node3D` "SirenHeadModel", script `scripts/models/siren_head_model.gd`)
Skeletal rig (`Skeleton3D` + skinned `ArrayMesh`) about 12 m tall: emaciated
mummified dark-brown/rust flesh, visible ribs, sunken waist, arms reaching
below the knees with long skeletal clawed fingers, a tall pole/spine for a
neck carrying **two asymmetrical black/rusted megaphone sirens** at different
heights, tangled black wires, tooth-lined metallic bell interiors.

```gdscript
enum Mode { IDLE, WALK, CRAWL }
const HEIGHT := 12.0
signal footstep(world_position: Vector3, strength: float)   # foot (or hand in CRAWL) plants; WALK 1.0, CRAWL 0.55
func set_mode(mode: int) -> void              # smooth ~0.8 s blend between upright and quadruped postures
func get_mode() -> int
func set_move_speed(speed_mps: float) -> void # gait frequency follows actual ground speed; 0 = standing still
func set_look_target(world_pos: Vector3, weight: float = 1.0) -> void  # sirens/pole turn towards it; weight 0 = neutral
func set_ground_sampler(sampler: Callable) -> void   # func(x: float, z: float) -> float for foot/hand planting
func set_idle_sway(amount: float) -> void     # 0..1 extra eerie sway (menu)
func play_scream(duration: float = 2.5) -> void      # sirens shake, body arches
func play_grab(target_world_pos: Vector3) -> void    # reach + grab (~1.4 s) for the kill sequence
func get_siren_sockets() -> Array[Node3D]     # 2 nodes at the siren mouths, -Z pointing out of each bell
func get_head_position() -> Vector3           # world point between the sirens
func get_chest_position() -> Vector3
```
* The model never moves its own root; the AI moves/rotates the root
  `Node3D` (or its parent) and reports speed with `set_move_speed()`.
* `WALK`: long heavy bipedal strides (~3.5–4 m), body bob, dangling arm swing,
  pole sway. `CRAWL`: drops onto all four limbs, torso near-horizontal, fast
  spider-like gallop with snappy limb motion.

### 7.2 `HelicopterModel` — `scenes/models/helicopter.tscn` (root "Helicopter", `scripts/models/helicopter_model.gd`)
Generic military transport helicopter (original design, olive drab), nose
along -Z, **open sliding side door on the right (+X)**, cabin interior (ribs,
canvas benches, cargo net, red tactical light), spinning main + tail rotors,
nav/strobe lights, optional searchlight. Adds itself to group `"helicopter"`.
```gdscript
func set_rotor_speed(revs_per_second: float) -> void   # visual rotor speed (default 5.0)
func set_cabin_light(intensity: float) -> void         # red tactical light 0..1 (flickers subtly by itself)
func set_searchlight(on: bool) -> void           # light + lens glow + visible fog beam
func aim_searchlight(world_target: Vector3) -> void   # call every frame while aiming (intro sweep, rescue)
func release_searchlight() -> void               # back to the default fixed aim (down and ahead)
func get_searchlight_origin() -> Vector3         # global position of the lens
func set_searchlight_shadows(on: bool) -> void   # shadowless by default
func get_seat_marker() -> Marker3D      # passenger eye position, looking out the open door (+X side)
func get_door_marker() -> Marker3D      # centre of the door opening, -Z of marker points outward (+X of heli)
func get_soldier_marker() -> Marker3D   # where the soldier sits (behind the passenger), facing the passenger/door
```

### 7.3 `SoldierModel` — `scenes/models/soldier.tscn` (root "Soldier", `scripts/models/soldier_model.gd`)
Helmeted soldier in fatigues and vest, procedurally animated.
```gdscript
signal push_contact          # the instant the hands hit the player during play_push()
func play_seated_idle() -> void
func play_push(duration: float = 0.9) -> void   # stands, lunges along -Z, arms thrust forward
```

### 7.4 `FPArms` — `scenes/models/fp_arms.tscn` (root "FPArms", `scripts/models/fp_arms.gd`)
First-person sleeve + hand with fingers, parented under the player camera
(origin = camera, arms in front along -Z). Hidden when idle.
```gdscript
signal bite                  # each bite moment (2–3 per eat)
signal eat_finished
func play_eat(food_id: StringName, duration: float = 2.6) -> void   # raises the food (built with FoodModels) to the mouth, bites shrink it, lowers
func is_busy() -> bool
```

### 7.5 `FoodModels` — `scripts/models/food_models.gd` (static)
```gdscript
static func build(food_id: StringName) -> Node3D   # &"apple" (~8 cm), &"canned_beans" (~11 cm can), &"ration" (~18×12×3 cm pouch); origin at bottom centre
```

## 8. World module (M2) — APIs

### 8.1 `ForestWorld` — `scenes/world/forest_world.tscn` (root "ForestWorld", `scripts/world/forest_world.gd`, group `"world"`)
Generates synchronously in `_ready()` (fixed seed → same map every run) and
owns its `WorldEnvironment`, moon `DirectionalLight3D`, sky, fog.
```gdscript
signal generation_finished
var is_generated: bool
func get_height(x: float, z: float) -> float
func get_normal(x: float, z: float) -> Vector3
func get_play_bounds() -> Rect2                 # x/z rectangle the player can move in (≈ ±240 m)
func get_spawn_transform() -> Transform3D       # landing spot in a tree-free clearing (radius ≥ 14 m); basis -Z = direction the player faces after standing up
func get_road_polyline() -> PackedVector3Array  # road centreline, ≈3 m spacing, y on ground
func get_trees_in_radius(center: Vector3, radius: float) -> PackedVector4Array   # (x, ground_y, z, trunk_radius)
func get_houses() -> Array[Dictionary]          # {id:int, center:Vector3, size:Vector3, yaw:float, door_position:Vector3, door_normal:Vector3}
func get_house_at(p: Vector3) -> int            # id of the house whose interior contains p, else -1
func get_loot_spawn_points() -> Array[Transform3D]   # on tables/shelves/floors inside houses, 3–5 per house
func get_patrol_points() -> PackedVector3Array  # ~24 ground waypoints over forest and road
func get_random_ground_point(rng: RandomNumberGenerator, min_dist_from_houses: float = 8.0) -> Vector3
```
World content: large night forest of tall pines (18–30 m, taller than Siren
Head), winding dirt road, 8–10 abandoned wooden houses beside the road with
enterable interiors, furniture, some flickering bulbs (`FlickerLight`),
props (utility poles with sagging wires, wrecked car, fences, logs, rocks),
night sky with moon, depth + height fog, animated ground-fog layers.

### 8.2 `MenuBackdrop` — `scenes/world/menu_backdrop.tscn` (root "MenuBackdrop", `scripts/world/menu_backdrop.gd`)
Small dense misty pine clearing for the main menu with its own environment.
```gdscript
func get_camera_transform() -> Transform3D       # menu camera (eye height, looking into the forest)
func get_siren_head_transform() -> Transform3D   # ~15 m in front of the camera, facing it (-Z towards camera), on the ground
```

### 8.3 Interactables
Any node in group `"interactable"` is a `CollisionObject3D` on layer 4 (or has
one as its direct parent/child) and implements:
```gdscript
func get_interact_prompt() -> String   # e.g. "Open door", "Pick up Canned Beans"
func interact(player: Node) -> void
func can_interact(player: Node) -> bool   # optional; assume true if missing
```
`HouseDoor` (M2) swings open/closed (tween), plays `door_open`/`door_close`,
and emits `Events.noise_emitted(position, 0.35)`. Doors are on layers 1+4.
House interiors are `Area3D` (layer 5, mask 2) that emit
`Events.player_entered_house(id)` / `player_exited_house(id)`.

## 9. Gameplay module (M3) — APIs and rules

### 9.1 `Player` — `scenes/player/player.tscn` (root `CharacterBody3D` "Player", `scripts/player/player.gd`, group `"player"`)
Capsule radius 0.35 m, height 1.8 m, eye 1.65 m. Camera child with a
`SpotLight3D` flashlight. First-person `FPArms` under the camera.
```gdscript
const MAX_HUNGER := 100.0
var hunger: float          # starts at 50 (the soldiers kept you starving)
var health: float          # 0..100
var stamina: float         # 0..100
func get_camera() -> Camera3D
func get_eye_position() -> Vector3
func get_look_direction() -> Vector3
func is_sprinting() -> bool
func is_indoors() -> bool
func is_alive() -> bool
func is_flashlight_on() -> bool
func set_control_enabled(enabled: bool) -> void
func add_camera_trauma(amount: float) -> void
func start_kill_sequence(killer: Node3D) -> void   # locks input, turns the camera to the killer's head, lifts slightly
func add_food(food_id: StringName) -> bool         # false when the 4-slot inventory is full
func eat_best_food() -> bool                       # eats the item that best fits current hunger; plays FPArms animation
```

### 9.2 Survival rules (numbers are part of the contract)
* **Win:** survive **480 s** of gameplay → `Game.trigger_victory()` → rescue
  sequence + victory screen.
* **Hunger:** max 100, start 50. Drain **1 per 10 s**; while sprinting the
  drain is **20 % faster** (1 per 8.333 s). At 0 hunger the player loses
  **12 health/s** → death cause `&"starvation"`. With hunger > 0 health
  regenerates 2/s.
* **Food:** `&"apple"` +25 ("Apple"), `&"canned_beans"` +35 ("Canned Beans"),
  `&"ration"` +40 ("Military Ration"). Pick up with *interact* (4-slot
  inventory), eat with *eat* (or the EAT touch button). Eating takes ~2.6 s,
  slows movement, disables sprint, plays `FPArms.play_eat()`, chew/crunch
  sounds on each `bite`, and screen feedback.
* **Stamina:** 100; sprint drains 16/s; regenerates 12/s after 1 s; when
  exhausted, sprint is locked until stamina ≥ 25 (plays `breath_loop`).
* **Speeds:** walk 3.2 m/s, sprint 6.2 m/s.
* **Noise:** sprint steps emit loudness 0.6, walk steps 0.15, eating 0.2,
  doors 0.35. Hearing radius = loudness × 60 m.
* **Controls:** actions `move_forward`, `move_back`, `move_left`,
  `move_right`, `sprint`, `interact`, `pause`, `eat`, `flashlight`,
  `look_left/right/up/down` (gamepad right stick). Touch UI (when
  `Settings.use_touch_controls()`): dynamic left joystick (drives the move
  actions with `Input.action_press(action, strength)`), right-half drag to
  look, buttons RUN (hold), USE, EAT (shows count), LIGHT, and a pause button.

### 9.3 Director curve (`Game.get_aggression()`)
`t = elapsed`: 0–45 s → 0.0 (no hunting at all); 45–150 s → 0.15→0.35;
150–330 s → 0.35→0.7; 330–480 s → 0.7→1.0. Smoothstep inside each band.

### 9.4 Intro cutscene timeline (`HelicopterIntro`)
Runs in the game scene, in the real world, above the spawn point.
* Helicopter flies along spawn forward (-Z of `get_spawn_transform()`), ~28 m
  above the spawn ground at push time, ~15 m/s. Emit `Events.intro_started`.
* 0.0 s fade in inside the cabin (seat marker, red light, rotor audio, cabin
  shake) looking out of the open right-side door at the fog-drowned forest.
* ~2.5 s the head turns to see the soldier rising; **4.0 s the soldier lunges**
  (`play_push`), on `push_contact` the camera is shoved out of the door
  (`heli_push_whoosh`).
* Tumbling fall (`fall_wind_rush`) ending **exactly at the spawn point**;
  impact → instant black + `impact_thud` + vibration + `tinnitus`, ~1.5 s black.
* Fade in lying on the forest floor looking up at the canopy and the
  departing helicopter, then a stand-up camera animation that ends exactly at
  the player's eye transform → `Game.begin_gameplay()`.
* "Tap to skip" after 1.5 s (always skipped on Retry).

### 9.5 Siren Head intro reveal (contract between M3, M4 and M1)
On `Events.intro_started`, the AI places Siren Head near
`spawn.origin + spawn_right * 32 + spawn_forward * 6` (ground-snapped;
`spawn_right = spawn.basis.x`, `spawn_forward = -spawn.basis.z`), nudged up to
10 m to the clearest spot (fewest trees within 7 m, not inside a house), idle,
looking up at the node in group `"helicopter"`. The cutscene camera looks
down-right out of the door around 1–3 s, aiming at the **actual** Siren Head
node (`get_chest_position()`), with a slight focus zoom, while the
helicopter's searchlight (`aim_searchlight`) sweeps across the forest onto
him, so the silhouette is caught in the beam ~60 m away in the fog. (Measured
in integration: at the original 90+ m point the figure was invisible.)
After `gameplay_started` Siren Head walks away from ~33 m (the player may
glimpse it striding off), then keeps > 90 m distance (teleporting only when
unseen) and never hunts for the first 45 s.

## 10. Graphics presets (M2 `Settings.get_graphics_config()` keys)

| key | Low | Medium | High | Ultra |
|---|---|---|---|---|
| `quality` / `name` | 0 "Low" | 1 "Medium" | 2 "High" | 3 "Ultra" |
| `render_scale` (viewport `scaling_3d_scale`) | 0.6 | 0.75 | 0.9 | 1.0 |
| `msaa` (`Viewport.MSAA_*`) | 0 | 0 | 1 (2×) | 2 (4×) |
| `fxaa` | false | true | false | false |
| `moon_shadows` | false | false | true | true |
| `directional_shadow_size` | 1024 | 1024 | 2048 | 4096 |
| `positional_shadow_atlas_size` | 1024 | 1024 | 2048 | 4096 |
| `flashlight_shadows` | false | true | true | true |
| `house_light_shadows` | false | false | false | true |
| `fog_layers` (ground fog sheets) | 2 | 4 | 6 | 8 |
| `fog_detail` (fog shader octaves/animation tier) | 0 | 1 | 2 | 3 |
| `tree_draw_distance` (m) | 70 | 100 | 140 | 200 |
| `detail_draw_distance` (m, grass/ferns/small props) | 20 | 30 | 45 | 60 |
| `detail_density` | 0.35 | 0.6 | 1.0 | 1.0 |
| `camera_far` (m) | 140 | 180 | 240 | 320 |
| `glow` | false | true | true | true |
| `ssao` | false | false | true | true |
| `max_fps` (`Engine.max_fps`, 0 = vsync) | 30 | 60 | 60 | 0 |

Fog density must hide the tree draw distance on every preset.

As built (M2): the depth fog is identical on every preset (eye level ≈ 19 %
at 30 m, 43 % at 50 m, 84 % at 87 m; a lighter aerial profile is blended in
for cameras 6–22 m above the terrain), `tree_draw_distance` is the far-LOD
distance and a ~70-triangle horizon LOD continues the forest to where the fog
is opaque. `fxaa` is ignored on `gl_compatibility` (Godot warns that it is
unsupported there), so Medium has no anti-aliasing.

## 11. Performance budget (mid-range Android, Medium preset)

* ≤ 250 draw calls and ≤ 400 k visible triangles in typical gameplay views.
* Forest = chunked `MultiMeshInstance3D` (≈ 48–64 m chunks) with a near and a
  far LOD mesh switched by `visibility_range_*`.
* Siren Head ≤ 25 k triangles; helicopter ≤ 20 k; soldier ≤ 6 k; FP arms ≤ 4 k.
* Procedural textures: generate with native calls (`NoiseTexture2D`,
  `FastNoiseLite.get_image()/get_seamless_image()`), ≤ 512², never per-pixel
  GDScript loops on large images. Prefer colouring grayscale noise in shaders.
* World generation ≤ 2 s on desktop (it blocks `_ready()` behind a loading
  overlay). Audio generation ≤ 6 s single-threaded on desktop (cached after the
  first launch).

## 12. Verification standard

Every module is verified with the real Godot 4.7.1 binary: no `SCRIPT ERROR`,
`Parse Error` or `ERROR:` lines at load or at runtime, and rendered
screenshots (GL Compatibility on Mesa llvmpipe under Xvfb) reviewed for every
visual feature.
