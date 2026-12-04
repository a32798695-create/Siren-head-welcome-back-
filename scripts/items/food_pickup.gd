class_name FoodPickup
extends Area3D
## A food item lying on a table, shelf or floor inside a house.
##
## Interactable (docs/ARCHITECTURE.md §8.3): an Area3D on layer 4 in group
## "interactable" that the player's interaction ray hits. Its model is built
## at runtime by M1's FoodModels (scripts/models/food_models.gd) and a faint
## glint (shaders/ui/pickup_glint.gdshader) makes it findable in the dark.

const FOOD_MODELS_PATH := "res://scripts/models/food_models.gd"
const GLINT_SHADER := preload("res://shaders/ui/pickup_glint.gdshader")
const LAYER_INTERACTABLE := 1 << 3
const GLINT_SIZE := 0.5

## Which food this is (&"apple", &"canned_beans" or &"ration").
@export var food_id: StringName = FoodData.APPLE

static var _glint_material: ShaderMaterial
static var _glint_mesh: QuadMesh

var _taken: bool = false


func _ready() -> void:
	collision_layer = LAYER_INTERACTABLE
	collision_mask = 0
	monitoring = false
	monitorable = true
	add_to_group("interactable")
	_add_collision()
	_add_model()
	_add_glint()


## Interactable contract: prompt shown by the HUD while aimed at.
func get_interact_prompt() -> String:
	var player := get_tree().get_first_node_in_group("player") as Player
	if player != null and player.is_inventory_full():
		return "Inventory full"
	return "Pick up %s" % FoodData.get_display_name(food_id)


## Interactable contract: only while there is a free inventory slot.
func can_interact(player: Node) -> bool:
	var survivor := player as Player
	return not _taken and survivor != null and not survivor.is_inventory_full()


## Interactable contract: moves the item into the player's inventory.
func interact(player: Node) -> void:
	var survivor := player as Player
	if not can_interact(player) or not survivor.add_food(food_id):
		return
	_taken = true
	remove_from_group("interactable")
	collision_layer = 0
	Audio.play_3d(&"pickup", global_position, -3.0, randf_range(0.95, 1.08), 20.0)
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * 0.05, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


func _add_collision() -> void:
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.2
	shape.shape = sphere
	shape.position.y = 0.09
	add_child(shape)


func _add_model() -> void:
	var builder = load(FOOD_MODELS_PATH)
	if builder == null:
		push_error("FoodPickup: %s is missing" % FOOD_MODELS_PATH)
		return
	var model = builder.build(food_id)
	if model is Node3D:
		add_child(model)
		model.rotation.y = randf() * TAU


func _add_glint() -> void:
	if _glint_material == null:
		_glint_material = ShaderMaterial.new()
		_glint_material.shader = GLINT_SHADER
		_glint_mesh = QuadMesh.new()
		_glint_mesh.size = Vector2(GLINT_SIZE, GLINT_SIZE)
	var glint := MeshInstance3D.new()
	glint.name = "Glint"
	glint.mesh = _glint_mesh
	glint.material_override = _glint_material
	glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glint.visibility_range_end = 18.0
	glint.position = Vector3(0.0, 0.13, 0.0)
	add_child(glint)
