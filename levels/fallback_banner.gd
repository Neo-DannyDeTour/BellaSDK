## Displays a compact status banner in fallback mode linking to the full asset archive.
class_name FallbackStarterBanner
extends CanvasLayer

## URL to the optional full project asset archive on Google Drive.
const FULL_ASSETS_URL: String = (
	"https://drive.google.com/drive/folders/" + "1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"
)


## Builds the lightweight HUD banner with controls hint and optional archive link.
func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS

	var margin: MarginContainer = MarginContainer.new()
	margin.name = "BannerMargin"
	margin.anchor_left = 0.0
	margin.anchor_top = 0.0
	margin.anchor_right = 0.0
	margin.anchor_bottom = 0.0
	margin.offset_left = 16.0
	margin.offset_top = 16.0
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(margin)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "BannerPanel"
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.84)
	style.border_color = Color(0.35, 0.55, 0.85, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override(&"panel", style)
	margin.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 4)
	panel.add_child(vbox)

	var title_label: Label = Label.new()
	title_label.text = "BellaSDK Starter Greybox (Full Asset Pack Not Installed)"
	vbox.add_child(title_label)

	var controls_label: Label = Label.new()
	controls_label.text = (
		"Move: WASD | Jump: Space | Sprint: Shift | " + "Crouch: Ctrl | Look: Mouse | Cursor: Esc"
	)
	vbox.add_child(controls_label)

	var actions_row: HBoxContainer = HBoxContainer.new()
	actions_row.add_theme_constant_override(&"separation", 12)
	vbox.add_child(actions_row)

	var link_button: LinkButton = LinkButton.new()
	link_button.text = "Download Optional Full Asset Pack (>4GB)"
	link_button.uri = FULL_ASSETS_URL
	actions_row.add_child(link_button)

	var dismiss_button: Button = Button.new()
	dismiss_button.text = "Hide"
	dismiss_button.pressed.connect(_on_dismiss_pressed)
	actions_row.add_child(dismiss_button)


## Hides the status banner when the user dismisses it.
func _on_dismiss_pressed() -> void:
	visible = false
