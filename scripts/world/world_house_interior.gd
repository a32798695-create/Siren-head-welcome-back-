class_name WorldHouseInterior
extends Area3D
## Trigger volume filling a house interior (physics layer 5, mask 2). Emits
## Events.player_entered_house / player_exited_house for the player body.

var house_id := -1


func _ready() -> void:
	collision_layer = 1 << 4
	collision_mask = 1 << 1
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"player"):
		Events.player_entered_house.emit(house_id)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group(&"player"):
		Events.player_exited_house.emit(house_id)
