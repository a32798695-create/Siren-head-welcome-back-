extends Node
## Global event bus (autoload singleton "Events").
##
## The four game modules (models, world, gameplay, AI/audio) never hold hard
## references to each other's scripts. They talk through these signals, through
## node groups ("player", "world", "siren_head", "interactable") and through the
## other autoloads (Settings, Audio, Game). See docs/ARCHITECTURE.md.
##
## Emit with `Events.<signal_name>.emit(...)`, listen with
## `Events.<signal_name>.connect(callable)`.

@warning_ignore_start("unused_signal")

# --- Game flow ----------------------------------------------------------------
## The game level finished loading and the helicopter intro begins.
signal intro_started
## The player has control; the 8-minute survival timer starts now.
signal gameplay_started
## Emitted about once per second while playing. Times are in seconds.
signal survival_tick(elapsed: float, remaining: float)
## The game was paused or resumed (pause menu, Android back button, focus loss).
signal game_paused(paused: bool)
## The run ended in death. cause is &"starvation" or &"siren_head".
signal player_died(cause: StringName)
## The player survived until the rescue.
signal player_won

# --- Player -------------------------------------------------------------------
signal hunger_changed(value: float, max_value: float)
signal health_changed(value: float, max_value: float)
signal stamina_changed(value: float, max_value: float)
## Carried food, as an Array of StringName food ids (&"apple", &"canned_beans", &"ration").
signal inventory_changed(food_ids: Array)
## A food item was consumed and restored `amount` hunger.
signal food_eaten(food_id: StringName, amount: float)
## Text for the interaction prompt; an empty string hides the prompt.
signal interact_prompt_changed(text: String)
## Something audible happened (sprinting, doors, eating). loudness is 0..1.
signal noise_emitted(position: Vector3, loudness: float)
signal flashlight_toggled(on: bool)

# --- World --------------------------------------------------------------------
signal player_entered_house(house_id: int)
signal player_exited_house(house_id: int)

# --- Threat (Siren Head) ------------------------------------------------------
## AI state name, e.g. &"patrol", &"stalk", &"hunt" (see SirenHeadAI.get_state()).
signal siren_head_state_changed(state: StringName)
## Edge-triggered: the player started (true) or stopped (false) looking at Siren Head.
signal siren_head_seen(is_seen: bool)
## A foot or hand of Siren Head hit the ground. intensity is 0..1 at the source.
signal siren_head_footstep(position: Vector3, intensity: float)
## Overall danger 0..1, drives music layers and screen effects.
signal threat_level_changed(level: float)
## Ask the player camera to shake. intensity is 0..1 trauma to add.
signal camera_shake(intensity: float, duration: float)
## Siren Head caught the player; controls lock and the kill sequence plays.
signal kill_sequence_started(killer: Node3D)

# --- Settings -----------------------------------------------------------------
## The graphics preset changed. config is Settings.get_graphics_config().
signal graphics_settings_changed(config: Dictionary)
signal audio_settings_changed
signal controls_settings_changed

@warning_ignore_restore("unused_signal")
