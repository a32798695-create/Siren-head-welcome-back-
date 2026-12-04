class_name FoodData
extends RefCounted
## Static food table of the survival rules (docs/ARCHITECTURE.md §9.2):
## ids, display names, hunger restored and the loot spawn weights.

const APPLE := &"apple"
const CANNED_BEANS := &"canned_beans"
const RATION := &"ration"

## Every food id, from the smallest to the biggest meal.
const ALL: Array[StringName] = [APPLE, CANNED_BEANS, RATION]

const _NAMES: Dictionary[StringName, String] = {
	APPLE: "Apple",
	CANNED_BEANS: "Canned Beans",
	RATION: "Military Ration",
}
const _HUNGER: Dictionary[StringName, float] = {
	APPLE: 25.0,
	CANNED_BEANS: 35.0,
	RATION: 40.0,
}
## Loot spawn probabilities (sum 1): apple 45 %, beans 35 %, ration 20 %.
const _SPAWN_WEIGHTS: Dictionary[StringName, float] = {
	APPLE: 0.45,
	CANNED_BEANS: 0.35,
	RATION: 0.2,
}


static func is_valid(food_id: StringName) -> bool:
	return _HUNGER.has(food_id)


## Human readable name, e.g. "Canned Beans".
static func get_display_name(food_id: StringName) -> String:
	return _NAMES.get(food_id, String(food_id).capitalize())


## Hunger points restored by eating the item.
static func get_hunger_value(food_id: StringName) -> float:
	return _HUNGER.get(food_id, 0.0)


## Picks a food id with the loot spawn weights.
static func pick_random(rng: RandomNumberGenerator) -> StringName:
	var roll := rng.randf()
	for food_id: StringName in ALL:
		roll -= _SPAWN_WEIGHTS[food_id]
		if roll < 0.0:
			return food_id
	return ALL.back()


## Chooses the item of `inventory` that best fits a hunger deficit: the biggest
## meal that is fully used, otherwise the smallest one (least waste).
## Returns -1 for an empty inventory.
static func best_index_for(inventory: Array[StringName], deficit: float) -> int:
	var best := -1
	var best_value := 0.0
	for i in inventory.size():
		var value := get_hunger_value(inventory[i])
		if value <= deficit + 0.5:
			if best < 0 or best_value > deficit + 0.5 or value > best_value:
				best = i
				best_value = value
		elif best < 0 or (best_value > deficit + 0.5 and value < best_value):
			best = i
			best_value = value
	return best
