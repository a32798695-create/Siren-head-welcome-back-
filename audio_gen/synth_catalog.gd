class_name SynthCatalog
extends RefCounted
## The procedural sound catalog (docs/ARCHITECTURE.md §6.3): every sound id
## the game may request, the recipe that synthesises it and a cost weight
## used to report generation progress. Recipes are static, deterministic
## (fixed seeds) and thread-safe, so each id can render on its own
## WorkerThreadPool task.

## Bump whenever a recipe changes: caches of older versions are discarded.
const VERSION := 1

## id -> approximate render cost (seconds of rendered audio, weighted by
## complexity). Only used to make the progress bar move evenly.
const WEIGHTS: Dictionary = {
	&"wind_loop": 14.0,
	&"night_insects_loop": 3.0,
	&"heli_interior_loop": 5.0,
	&"heli_rotor_loop": 5.0,
	&"siren_static_loop": 3.0,
	&"light_buzz_loop": 2.0,
	&"breath_loop": 3.0,
	&"music_menu": 10.0,
	&"music_ambient": 12.0,
	&"music_chase": 10.0,
	&"siren_wail": 12.0,
	&"siren_warble": 9.0,
	&"siren_broadcast": 12.0,
	&"siren_scream": 8.0,
	&"footstep_boom": 3.0,
	&"crawl_thump": 1.0,
	&"body_drop": 3.0,
	&"heli_push_whoosh": 1.0,
	&"fall_wind_rush": 2.0,
	&"impact_thud": 2.0,
	&"tinnitus": 1.0,
	&"player_step_dirt": 0.3,
	&"player_step_wood": 0.3,
	&"apple_bite": 0.5,
	&"chew": 1.0,
	&"swallow": 0.4,
	&"can_open": 0.6,
	&"wrapper_rustle": 0.6,
	&"pickup": 0.3,
	&"door_open": 1.2,
	&"door_close": 0.8,
	&"flashlight_click": 0.1,
	&"heartbeat": 0.5,
	&"stinger": 4.0,
	&"death_static": 1.5,
	&"victory": 4.0,
	&"twig_snap": 0.5,
	&"owl_hoot": 2.0,
	&"distant_metal": 4.0,
	&"ui_click": 0.1,
}


## Every catalog id, heaviest first (so worker threads finish together).
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in WEIGHTS:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return float(WEIGHTS[a]) > float(WEIGHTS[b]))
	return out


## True if `id` is part of the catalog.
static func has(id: StringName) -> bool:
	return WEIGHTS.has(id)


## Progress weight of `id` (0 for unknown ids).
static func weight(id: StringName) -> float:
	return float(WEIGHTS.get(id, 0.0))


## Synthesises one sound. Returns null for unknown ids.
static func build(id: StringName) -> AudioStreamWAV:
	match id:
		&"wind_loop":
			return SynthAmbience.wind_loop()
		&"night_insects_loop":
			return SynthAmbience.night_insects_loop()
		&"heli_interior_loop":
			return SynthAmbience.heli_interior_loop()
		&"heli_rotor_loop":
			return SynthAmbience.heli_rotor_loop()
		&"siren_static_loop":
			return SynthSiren.static_loop()
		&"light_buzz_loop":
			return SynthAmbience.light_buzz_loop()
		&"breath_loop":
			return SynthFoley.breath_loop()
		&"music_menu":
			return SynthMusic.music_menu()
		&"music_ambient":
			return SynthMusic.music_ambient()
		&"music_chase":
			return SynthMusic.music_chase()
		&"siren_wail":
			return SynthSiren.wail()
		&"siren_warble":
			return SynthSiren.warble()
		&"siren_broadcast":
			return SynthSiren.broadcast()
		&"siren_scream":
			return SynthSiren.scream()
		&"footstep_boom":
			return SynthCreature.footstep_boom()
		&"crawl_thump":
			return SynthCreature.crawl_thump()
		&"body_drop":
			return SynthCreature.body_drop()
		&"heli_push_whoosh":
			return SynthFoley.heli_push_whoosh()
		&"fall_wind_rush":
			return SynthFoley.fall_wind_rush()
		&"impact_thud":
			return SynthFoley.impact_thud()
		&"tinnitus":
			return SynthFoley.tinnitus()
		&"player_step_dirt":
			return SynthFoley.player_step_dirt()
		&"player_step_wood":
			return SynthFoley.player_step_wood()
		&"apple_bite":
			return SynthFoley.apple_bite()
		&"chew":
			return SynthFoley.chew()
		&"swallow":
			return SynthFoley.swallow()
		&"can_open":
			return SynthFoley.can_open()
		&"wrapper_rustle":
			return SynthFoley.wrapper_rustle()
		&"pickup":
			return SynthFoley.pickup()
		&"door_open":
			return SynthFoley.door_open()
		&"door_close":
			return SynthFoley.door_close()
		&"flashlight_click":
			return SynthFoley.flashlight_click()
		&"heartbeat":
			return SynthFoley.heartbeat()
		&"stinger":
			return SynthMusic.stinger()
		&"death_static":
			return SynthSiren.death_static()
		&"victory":
			return SynthMusic.victory()
		&"twig_snap":
			return SynthAmbience.twig_snap()
		&"owl_hoot":
			return SynthAmbience.owl_hoot()
		&"distant_metal":
			return SynthCreature.distant_metal()
		&"ui_click":
			return SynthFoley.ui_click()
	return null
