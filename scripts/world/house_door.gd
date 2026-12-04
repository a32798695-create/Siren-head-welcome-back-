class_name HouseDoor
extends AnimatableBody3D
## A hinged plank door the player can open and close (docs §8.3).
##
## The node sits on the hinge axis at floor level; the slab extends along +X
## when closed and swings by `open_angle` around Y (negative = into the house
## for a front door whose outside is -Z). Physics layers 1 (world) + 4
## (interactable). Opening/closing tweens the swing, plays door_open /
## door_close and emits Events.noise_emitted(position, 0.35).

const WIDTH := 0.92
const HEIGHT := 2.02
const THICKNESS := 0.05
const NOISE_LOUDNESS := 0.35

## Swing angle (radians) when fully open.
@export var open_angle := -1.75
## Starting state (some doors in the world are left ajar).
@export var start_open_amount := 0.0

var is_open := false
var _closed_yaw := 0.0
var _tween: Tween


func _ready() -> void:
	add_to_group(&"interactable")
	collision_layer = 1 | (1 << 3)
	collision_mask = 0
	sync_to_physics = true
	_closed_yaw = rotation.y
	if get_child_count() == 0:
		_build()
	if start_open_amount > 0.0:
		rotation.y = _closed_yaw + open_angle * start_open_amount
		is_open = start_open_amount > 0.5


func get_interact_prompt() -> String:
	return "Close door" if is_open else "Open door"


func can_interact(_player: Node) -> bool:
	return _tween == null or not _tween.is_running()


func interact(_player: Node) -> void:
	if not can_interact(_player):
		return
	is_open = not is_open
	var target := _closed_yaw + (open_angle if is_open else 0.0)
	_tween = create_tween()
	_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	if is_open:
		_tween.tween_property(self, "rotation:y", target, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		Audio.play_3d(&"door_open", global_position, 0.0, randf_range(0.92, 1.05), 40.0)
	else:
		_tween.tween_property(self, "rotation:y", target, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_tween.tween_callback(_on_closed)
	Events.noise_emitted.emit(global_position, NOISE_LOUDNESS)


func _on_closed() -> void:
	Audio.play_3d(&"door_close", global_position, 0.0, randf_range(0.95, 1.05), 40.0)


func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) ^ int(position.x * 100.0)
	var mb := WorldMeshBuilder.new()
	var boards := 5
	var board_w := WIDTH / float(boards)
	for i in boards:
		mb.color = Color(0.3, 0.28, 0.24, 0.2) if rng.randf() < 0.5 else Color(1, 1, 1, 0.05)
		mb.uv2 = Vector2(rng.randf(), 0.7)
		var h := HEIGHT - (rng.randf_range(0.0, 0.06) if i == boards - 1 else 0.0)
		# Board length (box X) stands vertical so the grain runs up the door.
		mb.add_box(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3((float(i) + 0.5) * board_w, h * 0.5, 0.0)),
				Vector3(h, board_w - 0.008, THICKNESS))
	# Z-brace on the inside face.
	mb.color = Color(1, 1, 1, 0.05)
	for y in [0.35, HEIGHT - 0.35]:
		mb.uv2 = Vector2(rng.randf(), 0.4)
		mb.add_box(Transform3D(Basis(), Vector3(WIDTH * 0.5, y, THICKNESS)), Vector3(WIDTH - 0.06, 0.12, 0.03))
	var diag := Vector3(WIDTH - 0.2, HEIGHT - 0.7, 0.0)
	mb.uv2 = Vector2(rng.randf(), 0.4)
	mb.add_beam(Vector3(0.1, 0.35, THICKNESS), Vector3(0.1, 0.35, THICKNESS) + diag, 0.03, 0.11, Vector3.BACK)
	# Knob and plate.
	mb.color = Color(0.25, 0.22, 0.18, 0.35)
	mb.uv2 = Vector2(rng.randf(), 0.8)
	for side in [-1.0, 1.0]:
		mb.add_box(Transform3D(Basis(), Vector3(WIDTH - 0.1, 1.0, side * (THICKNESS * 0.5 + 0.005))), Vector3(0.05, 0.14, 0.01))
		mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, side * PI * 0.5), Vector3(WIDTH - 0.1, 1.0, side * THICKNESS * 0.5)), 0.012, 0.012, 0.05, 6, false)
		mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, side * PI * 0.5), Vector3(WIDTH - 0.1, 1.0, side * (THICKNESS * 0.5 + 0.05))), 0.03, 0.03, 0.025, 8, true)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mb.commit()
	mi.material_override = WorldMaterials.structure_house()
	add_child(mi)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH, HEIGHT, THICKNESS + 0.04)
	cs.shape = box
	cs.position = Vector3(WIDTH * 0.5, HEIGHT * 0.5, 0.0)
	add_child(cs)
