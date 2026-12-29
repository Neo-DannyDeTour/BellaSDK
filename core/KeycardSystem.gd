## Global autoload that tracks and manages collected keycards.
##
## The KeycardSystem is responsible for storing the player's keycard inventory.
## It uses [StringName] identifiers to dynamically support any number of keycards
## without requiring hardcoded enums. It emits signals when cards are acquired
## or consumed.
extends Node

## Emitted when a new keycard is added to the inventory.
## [param card_id] The unique [StringName] identifier of the collected card.
signal card_picked_up(card_id: StringName)

## Emitted when a keycard is successfully consumed from the inventory.
## [param card_id] The unique [StringName] identifier of the used card.
signal card_used(card_id: StringName)

## The inventory now dynamically tracks [StringName] IDs instead of Enums.
## Stores all currently held keycard IDs.
var _inventory: Array[StringName] = []


## Connects [signal SceneTree.scene_changed] to reset collected keycards between scenes.
func _ready() -> void:
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		Utilities.safe_connect(tree.scene_changed, _on_scene_changed)


## Disconnects global [SceneTree] signals when exiting the tree.
func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_on_scene_changed):
		tree.scene_changed.disconnect(_on_scene_changed)


## Clears all collected keycards from the inventory.
func clear_inventory() -> void:
	if _inventory.is_empty():
		return
	print("KeycardSystem: Clearing ", _inventory.size(), " keycards from inventory.")
	_inventory.clear()


## Clears collected keycards when the [SceneTree] transitions to a new scene,
## unless an active [LevelTransitionCarryover] preserves keycards.
func _on_scene_changed() -> void:
	if (
		is_instance_valid(Global)
		and is_instance_valid(Global.transition_carryover)
		and Global.transition_carryover.should_preserve_keycards()
	):
		return
	clear_inventory()


## Returns a copy of all currently held keycard IDs.
func get_cards() -> Array[StringName]:
	return _inventory.duplicate()


## Replaces the current keycard inventory with unique IDs from [param cards].
func restore_cards(cards: Array[StringName]) -> void:
	_inventory.clear()
	for card_id: StringName in cards:
		if card_id != &"" and not _inventory.has(card_id):
			_inventory.append(card_id)


## Adds a keycard to the inventory if it doesn't already exist.
## [param card_id] The unique [StringName] identifier of the card to add.
func add_card(card_id: StringName) -> void:
	print("KeycardSystem: Added card ID ", card_id, " to inventory.")
	if not _inventory.has(card_id):
		_inventory.append(card_id)
		card_picked_up.emit(card_id)


## Checks if a specific keycard is currently in the inventory.
## [param card_id] The unique [StringName] identifier of the card to check.
## Returns true if the card is held, false otherwise.
func has_card(card_id: StringName) -> bool:
	return _inventory.has(card_id)


## Removes a keycard from the inventory if it exists.
## [param card_id] The unique [StringName] identifier of the card to consume.
func consume_card(card_id: StringName) -> void:
	print("KeycardSystem: Consumed card ID ", card_id, ".")
	if _inventory.has(card_id):
		_inventory.erase(card_id)
		card_used.emit(card_id)
