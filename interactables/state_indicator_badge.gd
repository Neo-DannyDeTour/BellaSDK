@tool
## Reusable high-contrast 3D state badge for world puzzle objects.
##
## Renders always-readable white text with a thick black outline so puzzle states
## remain clear in grayscale, under colorblind filters, and with photosensitivity
## mode enabled.
class_name StateIndicatorBadge
extends Label3D

## Default child node name used when auto-creating a persistent state badge.
const DEFAULT_NODE_NAME: String = "StateIndicatorLabel"
## Default world pixel size matching [KeycardLock] and [PuzzleSocket] badges.
const DEFAULT_PIXEL_SIZE: float = 0.004
## Default font size for crisp readability across a room.
const DEFAULT_FONT_SIZE: int = 36
## Default black outline thickness for high contrast against any background.
const DEFAULT_OUTLINE_SIZE: int = 12


## Applies high-contrast billboard defaults when constructed in code.
func _init() -> void:
	apply_high_contrast_style()


## Applies high-contrast white-on-black billboard styling to this badge.
func apply_high_contrast_style() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	double_sided = false
	no_depth_test = true
	pixel_size = DEFAULT_PIXEL_SIZE
	font_size = DEFAULT_FONT_SIZE
	outline_size = DEFAULT_OUTLINE_SIZE
	outline_modulate = Color.BLACK
	modulate = Color.WHITE


## Updates the badge text, enforces high-contrast colors, and sets visibility.
func set_state_text(badge_text: String, badge_visible: bool = true) -> void:
	visible = badge_visible
	modulate = Color.WHITE
	outline_modulate = Color.BLACK
	text = badge_text


## Resolves an existing [Label3D] on [param owner_node] or creates a [StateIndicatorBadge].
static func ensure_on(
	owner_node: Node3D,
	existing_label: Label3D = null,
	offset: Vector3 = Vector3.ZERO,
	node_name: String = DEFAULT_NODE_NAME,
) -> Label3D:
	if is_instance_valid(existing_label):
		return existing_label
	if not is_instance_valid(owner_node):
		return null
	var existing: Node = owner_node.get_node_or_null(node_name)
	if existing is Label3D:
		return existing as Label3D
	var badge: StateIndicatorBadge = StateIndicatorBadge.new()
	badge.name = node_name
	badge.position = offset
	owner_node.add_child(badge)
	return badge


## Updates any [Label3D] or [StateIndicatorBadge] with high-contrast white-on-black text.
static func update_label(
	label: Label3D,
	badge_text: String,
	badge_visible: bool = true,
) -> void:
	if not is_instance_valid(label):
		return
	if label is StateIndicatorBadge:
		(label as StateIndicatorBadge).set_state_text(badge_text, badge_visible)
		return
	label.visible = badge_visible
	label.modulate = Color.WHITE
	label.outline_modulate = Color.BLACK
	label.text = badge_text
