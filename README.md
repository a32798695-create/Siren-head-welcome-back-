# Siren Head: Welcome Back

An atmospheric first-person survival horror game for **Android** (and desktop),
made with **Godot 4.7** in GDScript. Everything you see and hear is generated
by code when the game starts: there are no image, model or audio files in
the project.

A military helicopter drops you, not entirely voluntarily, into a foggy
night-time pine forest. Rescue arrives in **eight minutes**. Until then you
have to stay fed, scavenge the abandoned houses along the old dirt road, and
stay away from the twelve-metre thing with sirens for a head that is already
watching you from the trees.

## Gameplay

* **Survive 8:00.** A small digital watch on the HUD counts down to the
  rescue. When it reaches zero a helicopter finds you with its searchlight.
* **Hunger.** Starts at 50/100 and drops by 1 every 10 seconds, 20 % faster
  while sprinting. At 0 you lose health quickly and die.
* **Food.** Apples (+25), canned beans (+35) and military rations (+40) lie in
  the abandoned houses (flickering lights, doors that creak open). You can carry four
  items. Eating plays a first-person eating animation and makes a little noise.
* **Stamina.** Sprinting drains stamina; when you are exhausted you have to
  recover before you can run again.
* **Siren Head.** It stalks you at 25–50 m, hides behind trees and stands
  watching you from the fog. It patrols with heavy, ground-shaking
  footsteps. Noise (sprinting, doors, eating) draws its attention, and the
  longer you survive the more aggressive it gets. When it hunts, it drops onto
  all fours and crawls after you like a spider.

## Controls

| Action | Touch (Android) | Keyboard / mouse | Gamepad |
|---|---|---|---|
| Move | Floating joystick (left side of the screen) | W A S D / arrow keys | Left stick |
| Look | Drag on the right side of the screen | Mouse | Right stick |
| Sprint | RUN (hold) | Shift | L3 / LB |
| Use / pick up / doors | USE | E | A |
| Eat best food | EAT | Q | Y |
| Flashlight | LIGHT | F | X |
| Pause | Pause button or the Android back button | Esc / P | Start |

Touch controls are shown automatically on touch screens; **Settings →
Touch controls** can force them on or off. Look sensitivity, inverted Y and
vibration are in the same menu. The game pauses itself when the app loses
focus.

## Graphics settings

**Settings → Quality** switches between four presets **in real time** (also
from the pause menu):

| | Low | Medium | High | Ultra |
|---|---|---|---|---|
| 3D render scale | 60 % | 75 % | 90 % | 100 % |
| Anti-aliasing (MSAA) | off | off | 2× | 4× |
| Moon shadows | off | off | on | on |
| Shadow map / atlas size | 1024 | 1024 | 2048 | 4096 |
| Flashlight shadows | off | on | on | on |
| Ground-fog layers / fog detail | 2 / low | 4 / medium | 6 / high | 8 / max |
| Tree draw distance | 70 m | 100 m | 140 m | 200 m |
| Grass and small props | 20 m, sparse | 30 m | 45 m, full | 60 m, full |
| Glow | off | on | on | on |
| SSAO | off | off | on | on |
| Frame rate cap | 30 | 60 | 60 | display refresh rate |

The settings menu also has Master, Music and Effects volume sliders.
Everything is saved to `user://settings.cfg`.

## Running the project

1. Install **Godot 4.7** (standard build, not .NET).
2. Open the folder in the Godot project manager (Import → `project.godot`).
3. Press **F5**. The first launch synthesises all 40 sounds and music tracks
   on background threads (about 3 seconds on a desktop, longer on a phone,
   with a progress bar on the boot screen) and caches them in
   `user://audio_cache/`, so later launches start almost instantly.

The project uses the **Compatibility** renderer (OpenGL ES 3 / OpenGL 3.3)
everywhere so that it runs on mid-range phones, and Jolt Physics.

## Building the Android APK

1. In Godot: **Editor → Manage Export Templates → Download and Install**.
2. **Editor Settings → Export → Android**: set the Android SDK path, the Java
   SDK path (JDK 17+) and a debug keystore. For a release build, also set a
   release keystore under **Project → Export → Android → Keystore**.
3. **Project → Export → Android → Export Project** (the preset is already
   configured: package `org.sirenhead.welcomeback`, arm64-v8a, landscape,
   immersive mode, vibration permission).

Or from the command line:

```bash
godot --headless --path . --export-debug "Android" build/SirenHeadWelcomeBack.apk
```

Install on a phone with `adb install -r build/SirenHeadWelcomeBack.apk`, or
copy the APK to the phone and open it. You may need to allow installing apps
from unknown sources. Android 7.0 or newer is required.

## How it is built

The code is split into four modules that talk to each other only through a
small set of autoloads, an event bus and documented node APIs (see
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)).

| Folder | Contents |
|---|---|
| `scripts/models`, `scenes/models`, `shaders/models` | Procedural meshes, skinning and animation: Siren Head (bipedal walk, quadruped crawl, scream and grab), the helicopter, the soldier, first-person arms with the eating animation, food items. Built with `SurfaceTool`/`ArrayMesh` and noise-based textures. |
| `scripts/world`, `scenes/world`, `shaders/world` | The forest: height-map terrain, winding dirt road, chunked multimesh pine forest with LODs, undergrowth, enterable abandoned houses with furniture, flickering lights and doors, night sky, moon, layered fog, the main-menu backdrop, and the `Settings` autoload with the quality presets. |
| `scripts/game`, `scripts/player`, `scripts/cutscene`, `scripts/items`, `scripts/ui`, `shaders/ui` | The `Game` state machine and timer, the first-person controller, hunger, stamina and inventory, the helicopter intro, death and rescue sequences, the menus, HUD and touch controls. |
| `scripts/ai`, `scenes/ai`, `audio_gen` | Siren Head's AI (stalk, patrol, investigate, hunt, search, kill), and the `Audio` autoload that synthesises every sound into `AudioStreamWAV` buffers: civil-defence sirens, radio static, emergency tones, footsteps, the helicopter, wind, insects, the eating sounds and the dark ambient score. |
| `scripts/autoload` | `Events` (signal bus), `Settings`, `Audio`, `Game`. |

## Credits

Siren Head is a creature created by artist **Trevor Henderson**. This is
an unofficial, non-commercial fan game. All code, models, textures, sounds
and music in it were generated procedurally for this project.

---

### Кратко по-русски

**Siren Head: Welcome Back** — хоррор на выживание для Android на Godot 4.7.
Продержитесь 8 минут в ночном лесу до прибытия спасателей, ищите еду в
заброшенных домах и не попадайтесь Siren Head. Управление на телефоне:
джойстик слева, обзор свайпом справа, кнопки RUN / USE / EAT / LIGHT, пауза —
кнопкой или системной кнопкой «Назад». Качество графики (Low / Medium / High /
Ultra) и громкость меняются в настройках прямо во время игры. Вся графика,
звук и музыка генерируются кодом при запуске.
