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


## Registers the autoload in the saveable group for save/load persistence.
func _ready() -> void:
	if not is_in_group("saveable"):
		add_to_group("saveable")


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


## Returns a shallow copy of all currently held keycard identifiers.
func get_inventory() -> Array[StringName]:
	return _inventory.duplicate()


## Clears all keycards from inventory and notifies HUD listeners for each removed card.
func reset_inventory() -> void:
	var previous_cards: Array[StringName] = _inventory.duplicate()
	_inventory.clear()
	for card_id: StringName in previous_cards:
		card_used.emit(card_id)


## Serializes held keycard identifiers for [SaveManager] persistence.
func get_save_data() -> Dictionary:
	var serialized_cards: Array[String] = []
	for card_id: StringName in _inventory:
		serialized_cards.append(String(card_id))
	return {"inventory": serialized_cards}


## Restores held keycards from saved state, replacing any current inventory cleanly.
## [param data] Deserialized save dictionary containing an [code]inventory[/code] array.
func load_save_data(data: Dictionary) -> void:
	reset_inventory()
	var raw_inventory: Variant = data.get("inventory", [])
	if raw_inventory is Array:
		for item: Variant in raw_inventory as Array:
			var card_str: String = str(item)
			if not card_str.is_empty():
				add_card(StringName(card_str))
