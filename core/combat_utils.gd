## Shared combat damage dispatch utilities in [CombatUtils].
class_name CombatUtils
extends Object


## Applies damage to [param target] or its immediate parent via `take_damage`, `apply_damage`,
## or a resolved [HealthComponent]. Returns true if damage was dispatched to a receiver.
static func apply_damage(
	target: Object, amount: int, hit_pos: Vector3 = Vector3.INF, direction: Vector3 = Vector3.ZERO
) -> bool:
	if not is_instance_valid(target) or amount <= 0:
		return false

	if _try_dispatch_to_object(target, amount, hit_pos, direction, true):
		return true

	if target is Node:
		var parent_node: Node = (target as Node).get_parent()
		if is_instance_valid(parent_node):
			return _try_dispatch_to_object(parent_node, amount, hit_pos, direction, false)

	return false


## Attempts to dispatch damage directly to [param receiver] via method or [HealthComponent].
static func _try_dispatch_to_object(
	receiver: Object, amount: int, hit_pos: Vector3, direction: Vector3, search_descendants: bool
) -> bool:
	if receiver.has_method(&"take_damage"):
		_invoke_take_damage(receiver, amount, hit_pos, direction)
		return true

	if receiver.has_method(&"apply_damage"):
		receiver.call(&"apply_damage", float(amount))
		return true

	if receiver is Node:
		var health_comp: HealthComponent = HealthComponent.resolve_from(
			receiver as Node, search_descendants
		)
		if health_comp != null:
			health_comp.take_damage(amount, hit_pos)
			return true

	return false


## Calls `take_damage` with an argument count matching [param receiver]'s method signature.
static func _invoke_take_damage(
	receiver: Object, amount: int, hit_pos: Vector3, direction: Vector3
) -> void:
	var method_info: Dictionary = _find_method_info(receiver, &"take_damage")
	var args_raw: Variant = method_info.get("args", [])
	var args: Array = args_raw if args_raw is Array else []
	var arg_count: int = args.size()

	if arg_count >= 3:
		receiver.call(&"take_damage", amount, hit_pos, direction)
	elif arg_count == 2:
		var second_arg: Variant = args[1]
		var second_type: int = TYPE_NIL
		if second_arg is Dictionary:
			var second_dict: Dictionary = second_arg as Dictionary
			second_type = int(second_dict.get("type", TYPE_NIL))
		if second_type == TYPE_VECTOR3 or second_type == TYPE_NIL:
			receiver.call(&"take_damage", amount, hit_pos)
		else:
			receiver.call(&"take_damage", amount)
	elif arg_count == 1:
		receiver.call(&"take_damage", amount)
	else:
		receiver.call(&"take_damage")


## Finds the method metadata dictionary for [param method_name] on [param target].
static func _find_method_info(target: Object, method_name: StringName) -> Dictionary:
	var target_name: String = String(method_name)
	for method_info: Dictionary in target.get_method_list():
		if String(method_info.get("name", "")) == target_name:
			return method_info
	return {}
