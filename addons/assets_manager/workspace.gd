@tool
extends VBoxContainer

const LibraryList = preload("res://addons/assets_manager/library_list.gd")
const KeyboardHelp = preload("res://addons/assets_manager/keyboard_help.gd")
const ModelAxes = preload("res://addons/assets_manager/model_axes.gd")
const ModelDebug = preload("res://addons/assets_manager/model_debug.gd")
const ModelGrid = preload("res://addons/assets_manager/model_grid.gd")
const GridIcons = preload("res://addons/assets_manager/grid_icons.gd")
const SampleTextures = preload("res://addons/assets_manager/sample_textures.gd")
const SceneBundle = preload("res://addons/assets_manager/scene_bundle.gd")
const AudioWaveform = preload("res://addons/assets_manager/audio_waveform.gd")
const AudioExtract = preload("res://addons/assets_manager/audio_extract.gd")
const CharacterWizard = preload("res://addons/assets_manager/character_wizard.gd")
const IMAGES = ["png", "jpg", "jpeg", "webp", "svg", "svgz", "bmp", "tga", "exr", "hdr", "ktx", "ktx2", "dds", "basis"]
const AUDIO = ["wav", "ogg", "mp3"]
const VIDEOS = ["ogv", "ogm", "webm", "mp4", "mov", "mkv"]
const FONTS = ["ttf", "otf", "ttc", "otc", "woff", "woff2", "pfb", "pfm", "fnt", "font"]
const MODELS = ["gltf", "glb", "obj", "fbx", "blend", "dae"]
const SCENES = ["tscn", "scn"]
const SCRIPTS = ["gd", "cs", "gdextension"]
const SHADERS = ["gdshader", "gdshaderinc", "shader"]
const RESOURCES = ["tres", "res", "material", "anim", "mesh"]
const ARCHIVES = ["zip", "zipx", "rar", "7z", "tar", "tgz", "gz", "bz2", "tbz2", "xz", "txz", "zst", "pck", "pak"]
const CATEGORIES = ["All", "Folders", "Images", "3D", "2D", "Sound", "Video", "Font", "Scenes", "Materials", "Particles", "Animations", "Tiles", "Physics", "Navigation", "Environment", "Scripts", "Shaders", "Resources", "Tags", "Blacklisted", "ZIP", "Other"]
const FILE_CATEGORIES = ["All", "Images", "3D", "2D", "Sound", "Video", "Font", "Scenes", "Materials", "Particles", "Animations", "Tiles", "Physics", "Navigation", "Environment", "Scripts", "Shaders", "Resources", "ZIP", "Other"]
const MODEL_FORWARD_DIRECTIONS = ["+Z", "-Z", "+Y", "-Y"]
const MODEL_PREVIEW_FOV := 50.0
const MODEL_MIN_ZOOM := 0.001
const GLB_SCALES_PATH := "res://.asset_manager/data/glb_scales.json"
const BLACKLIST_PATH := "res://.asset_manager/data/blacklist.json"
const TAGS_PATH := "res://.asset_manager/data/tags.json"
const LEGACY_GLB_SCALES_PATH := "res://.asset_manager_glb_scales.json"
const DEFAULT_ZOOM_INFLUENCE := 0.1
const DEFAULT_ROTATION_SPEED := 2.86
const DEFAULT_ANIMATION_SPEED := 1.0
const DEFAULT_NORMAL_LENGTH := 0.02
const DEFAULT_PREVIEW_VOLUME := 0.46
const SHADER_BUTTON_WIDTH_SCALE := 0.6
const MISSING_DESTINATION := "<unset>"
const DONATION_URL := "https://donate.stripe.com/6oUaEZ71rfNN0IPeK00co00"
const LIBRARY_ICON = """<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 20 20">
<path fill="#218c45" stroke="#77d997" stroke-width="1.2" d="M3 2.5h11.5a2 2 0 0 1 2 2V17H4.5A2.5 2.5 0 0 1 2 14.5V4a1.5 1.5 0 0 1 1-1.5z"/>
<path fill="#e1f4e3" d="M4.6 14h10.5v2H4.6a1 1 0 0 1 0-2z"/>
<path fill="none" stroke="#a9e5b7" stroke-width="1.2" d="M5 3.5v9M7 6h6M7 8.5h5"/>
</svg>"""
const SETTINGS_ICON = """<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 20 20">
<g fill="#c6d3df">
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(45 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(90 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(135 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(180 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(225 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(270 10 10)"/>
<rect x="8.5" y="0.5" width="3" height="5" rx="0.5" transform="rotate(315 10 10)"/>
<path fill-rule="evenodd" d="M10 3a7 7 0 1 0 0 14 7 7 0 1 0 0-14z M10 7a3 3 0 1 0 0 6 3 3 0 1 0 0-6z"/>
</g></svg>"""

class ShaderParameters extends RefCounted:
	var material: ShaderMaterial
	var original: ShaderMaterial
	var uniforms: Dictionary = {}

	static func uses_texture_chooser(uniform: Dictionary) -> bool:
		return uniform["type"] == TYPE_OBJECT and uniform.get("hint_string", "") == "Texture2D"

	func _init(current: ShaderMaterial, baseline: ShaderMaterial) -> void:
		material = current
		original = baseline
		for uniform in material.shader.get_shader_uniform_list():
			uniforms[uniform["name"]] = uniform

	func _get_property_list() -> Array[Dictionary]:
		var properties: Array[Dictionary] = []
		for uniform in uniforms.values():
			if not uses_texture_chooser(uniform):
				properties.append(uniform.duplicate())
		return properties

	func _get(property: StringName) -> Variant:
		if uniforms.has(str(property)):
			return material.get("shader_parameter/" + str(property))
		return null

	func _set(property: StringName, value: Variant) -> bool:
		if not uniforms.has(str(property)):
			return false
		material.set_shader_parameter(property, value)
		return true

	func _property_can_revert(property: StringName) -> bool:
		return uniforms.has(str(property))

	func _property_get_revert(property: StringName) -> Variant:
		return original.get("shader_parameter/" + str(property))


enum MenuAction {
	CHOOSE_LIBRARY, REFRESH, SELECT_ALL, SET_DESTINATION,
	COPY_SELECTED, COPY_ALL, COPY_ROOT, COPY_FILESYSTEM, PLAY_AUDIO, VIEW_FILES, CREATE_CHARACTER, RENAME, EXTRACT_PROJECT,
	BLACKLIST, UNBLACKLIST, TAGS, CREATE_TAG
}
enum ImportPolicy { SKIP, RENAME, REPLACE }

var library_dir := ""
var category := "All"
var category_extension := ""
var selected_tag := ""
var files: Array[String] = []
var selected := ""
var preview_serial := 0
var scan_errors: Array[String] = []
var category_tree: Tree
var category_items: Dictionary = {}
var category_extensions: Dictionary = {}
var split: HSplitContainer
var search: LineEdit
var list: LibraryList
var folder_list: LibraryList
var folder_panel: VBoxContainer
var folder_filter: OptionButton
var active_list: ItemList
var library_button: Button
var library_path_option: OptionButton
var bookmarks_button: MenuButton
var sort_option: OptionButton
var grid_button: Button
var show_blacklisted_button: Button
var blacklist: Dictionary = {}
var blacklist_error := ""
var checking_blacklist := false
var tags: Dictionary = {}
var tags_error := ""
var tag_input: LineEdit
var tag_dialog: ConfirmationDialog
var tag_error: Label
var tag_pending_data: Dictionary = {}
var tag_menu: PopupMenu
var tag_menu_names: Array[String] = []
var thumbnail_cache: Dictionary = {}
var grid_icon_cache: Dictionary = {}
var native_type_cache: Dictionary = {}
var thumbnail_queue: Array[Dictionary] = []
var thumbnail_busy := false
var index_thread: Thread
var index_timer := 0.0
var index_epoch := 0
var index_stamps: Dictionary = {}
var folder_category := "All"
var viewed_folder := ""
var folder_files: Array[String] = []
var library_count: Label
var picture: TextureRect
var shader_material: ShaderMaterial
var shader_original: ShaderMaterial
var shader_preview_depth_fix := false
var shader_parameters: ShaderParameters
var shader_panel: VBoxContainer
var shader_overlay: Control
var shader_overlay_panel: PanelContainer
var shader_overlay_toggle: Button
var shader_scroll: ScrollContainer
var shader_inspector: EditorInspector
var shader_fallback_editors: VBoxContainer
var shader_texture_controls: VBoxContainer
var shader_save_dialog: FileDialog
var shader_sample_button: Button
var shader_sample_dialog: ConfirmationDialog
var shader_project_texture_dialog: FileDialog
var shader_sample_search: LineEdit
var shader_sample_library_only: CheckButton
var shader_sample_list: ItemList
var shader_sample_error: Label
var shader_sample_preview: TextureRect
var shader_sample_preview_label: Label
var shader_sample_thumbnail_queue: Array[Dictionary] = []
var shader_sample_polygon: Polygon2D
var shader_sample_texture: Texture2D
var shader_sample_name := "Checkerboard"
var shader_sample_candidates: Array[Dictionary] = []
var shader_sample_presets: Dictionary = {}
var shader_sample_uniform := ""
var preview_message: Label
var font_sample: Label
var font_text: LineEdit
var waveform: AudioWaveform
var audio_controls: VBoxContainer
var audio_button: Button
var audio_stop: Button
var audio_time: Label
var audio_scroll: HScrollBar
var audio_extract_button: Button
var audio_selection_label: Label
var extraction: AudioExtract
var audio_paused_position := 0.0
var audio_paused_seek := false
var scene2d_container: SubViewportContainer
var scene2d_viewport: SubViewport
var scene2d_root: Node2D
var scene2d_camera: Camera2D
var scene2d_bounds := Rect2()
var model_container: SubViewportContainer
var model_axes: Control
var model_viewport: SubViewport
var model_root: Node3D
var model_environment: Environment
var model_debug: ModelDebug
var model_grid: ModelGrid
var preview_model: Node
var model_pivot: Node3D
var model_orientation: Node3D
var model_scale_node: Node3D
var model_camera: Camera3D
var model_center := Vector3.ZERO
var model_base_bounds_size := Vector3.ZERO
var model_bounds_size := Vector3.ZERO
var model_scale := Vector3.ONE
var glb_scales: Dictionary = {}
var glb_scales_error := ""
var glb_scales_dirty := false
var glb_scales_delay := 0.0
var model_mesh_statistics: Dictionary = {}
var model_radius := 0.0
var model_horizontal_radius := 0.0
var model_half_height := 0.0
var model_zoom := 1.0
var model_pan := Vector2.ZERO
var model_zoom_influence := DEFAULT_ZOOM_INFLUENCE
var model_rotation_speed := DEFAULT_ROTATION_SPEED
var model_animation_speed := DEFAULT_ANIMATION_SPEED
var model_normal_length := DEFAULT_NORMAL_LENGTH
var model_dragging := false
var model_panning := false
var model_drag_distance := 0.0
var model_frozen := false
var frozen_animation_players: Array[AnimationPlayer] = []
var model_controls: VBoxContainer
var model_actions: HBoxContainer
var model_animation_controls: HBoxContainer
var model_forward: OptionButton
var model_reset: Button
var model_scale_controls: HBoxContainer
var model_scale_slider: HSlider
var model_scale_input: SpinBox
var model_save_button: Button
var model_save_dialog: FileDialog
var model_wireframe: Button
var model_normals: Button
var model_grid_controls: HFlowContainer
var model_grid_button: Button
var model_grid_units: Button
var model_grid_spacing: Label
var model_background: ColorPickerButton
var model_statistics: Label
var animation_label: Label
var previous_animation: Button
var next_animation: Button
var model_animations: Array[Dictionary] = []
var model_animation_players: Array[AnimationPlayer] = []
var animation_index := -1
var info: RichTextLabel
var info_toggle: Button
var preview_info := ""
var status_message := ""
var player: AudioStreamPlayer
var directory_dialog: FileDialog
var destination_dialog: FileDialog
var destination_category := ""
var context_menu: PopupMenu
var rename_dialog: ConfirmationDialog
var rename_template: LineEdit
var rename_error: Label
var rename_preview: ItemList
var rename_paths: Array[String] = []
var help_dialog: AcceptDialog
var help_text: RichTextLabel
var status_dialog: AcceptDialog
var status_details: RichTextLabel
var settings_button: Button
var settings_dialog: AcceptDialog
var settings_scroll: ScrollContainer
var donation_button: Button
var donation_style: StyleBoxFlat
var donation_tween: Tween
var import_policy: OptionButton
var replace_dialog: ConfirmationDialog
var replace_files: ItemList
var pending_import: Dictionary = {}
var zoom_influence_input: SpinBox
var rotation_speed_slider: HSlider
var rotation_speed_input: SpinBox
var animation_speed_slider: HSlider
var animation_speed_input: SpinBox
var uniform_visibility_slider: HSlider
var uniform_visibility_input: SpinBox
var volume_slider: HSlider
var volume_input: SpinBox
var normal_length_slider: HSlider
var normal_length_input: SpinBox
var character_wizard: CharacterWizard
var range_anchor := -1
var range_base := PackedInt32Array()


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	search = LineEdit.new()
	search.placeholder_text = "Fuzzy search library"
	search.custom_minimum_size.x = 180
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(_search_changed)
	toolbar.add_child(search)
	info_toggle = Button.new()
	info_toggle.toggle_mode = true
	info_toggle.button_pressed = true
	info_toggle.toggled.connect(_set_info_visible)
	toolbar.add_child(info_toggle)
	_update_info_toggle()
	var editor_scale := EditorInterface.get_editor_scale()
	settings_button = Button.new()
	var settings_icon := Image.new()
	var settings_icon_error := settings_icon.load_svg_from_string(SETTINGS_ICON, editor_scale)
	if settings_icon_error == OK:
		settings_button.icon = ImageTexture.create_from_image(settings_icon)
	else:
		push_error("Could not create settings button icon: " + error_string(settings_icon_error))
		settings_button.text = "Settings"
	settings_button.tooltip_text = "Asset Manager settings (Ctrl+Alt+W)"
	settings_button.custom_minimum_size = Vector2(32, 28) * editor_scale
	settings_button.pressed.connect(_show_settings)
	toolbar.add_child(settings_button)
	var help_button := Button.new()
	help_button.icon = EditorInterface.get_editor_theme().get_icon("Help", "EditorIcons")
	help_button.tooltip_text = "Keyboard shortcuts (F1)"
	help_button.custom_minimum_size = Vector2(32, 28) * editor_scale
	help_button.pressed.connect(_show_help)
	toolbar.add_child(help_button)

	split = HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	var library_header := HBoxContainer.new()
	left.add_child(library_header)
	library_path_option = OptionButton.new()
	library_path_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	library_path_option.custom_minimum_size.x = 80 * editor_scale
	library_path_option.fit_to_longest_item = false
	library_path_option.clip_text = true
	library_path_option.item_selected.connect(_library_path_selected)
	library_header.add_child(library_path_option)
	grid_button = Button.new()
	grid_button.text = "Grid"
	grid_button.toggle_mode = true
	grid_button.tooltip_text = "Toggle thumbnail grid"
	grid_button.toggled.connect(_set_grid_view)
	library_header.add_child(grid_button)
	library_button = Button.new()
	library_button.tooltip_text = "Choose library directory (Ctrl+Alt+L)"
	library_button.custom_minimum_size = Vector2(32, 28) * editor_scale
	var library_icon := Image.new()
	var icon_error := library_icon.load_svg_from_string(LIBRARY_ICON, editor_scale)
	if icon_error == OK:
		library_button.icon = ImageTexture.create_from_image(library_icon)
	else:
		push_error("Could not create library button icon: " + error_string(icon_error))
		library_button.text = "Choose library"
	library_button.pressed.connect(_choose_library)
	library_header.add_child(library_button)
	bookmarks_button = MenuButton.new()
	bookmarks_button.text = "★"
	bookmarks_button.tooltip_text = "Favorites and recent libraries"
	bookmarks_button.about_to_popup.connect(_populate_bookmarks)
	bookmarks_button.get_popup().id_pressed.connect(_bookmark_action)
	library_header.add_child(bookmarks_button)
	var browse_toolbar := HBoxContainer.new()
	left.add_child(browse_toolbar)
	sort_option = OptionButton.new()
	sort_option.tooltip_text = "Sort library and folder files"
	for name in ["Path", "Name", "Type", "Modified"]:
		sort_option.add_item(name)
	sort_option.item_selected.connect(func(_index: int):
		_populate()
		if folder_list.visible:
			_populate_folder_files()
	)
	browse_toolbar.add_child(sort_option)
	show_blacklisted_button = Button.new()
	show_blacklisted_button.text = "Show hidden"
	show_blacklisted_button.tooltip_text = "Show blacklisted files without removing them from the blacklist"
	show_blacklisted_button.toggle_mode = true
	show_blacklisted_button.button_pressed = bool(EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "show_blacklisted", false))
	show_blacklisted_button.toggled.connect(_toggle_blacklisted_visibility)
	browse_toolbar.add_child(show_blacklisted_button)
	library_count = Label.new()
	library_count.clip_text = true
	library_count.tooltip_text = "Files shown and selected"
	browse_toolbar.add_child(library_count)

	var viewers := HSplitContainer.new()
	viewers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(viewers)
	var categories_panel := VBoxContainer.new()
	categories_panel.custom_minimum_size.x = 120 * editor_scale
	categories_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	categories_panel.size_flags_stretch_ratio = 0.4
	viewers.add_child(categories_panel)
	var categories_title := Label.new()
	categories_title.text = "Categories"
	categories_panel.add_child(categories_title)
	category_tree = Tree.new()
	category_tree.hide_root = true
	category_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	category_tree.item_selected.connect(_category_tree_selected)
	category_tree.set_drag_forwarding(Callable(), _can_drop_tag, _drop_tag)
	categories_panel.add_child(category_tree)
	var files_panel := VBoxContainer.new()
	files_panel.custom_minimum_size.x = 140 * editor_scale
	files_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	files_panel.size_flags_stretch_ratio = 0.6
	viewers.add_child(files_panel)
	var files_title := Label.new()
	files_title.text = "Files"
	files_panel.add_child(files_title)
	list = LibraryList.new()
	list.drag_validator = _validate_library_drag
	list.tag_drag_source = _tag_drag_data.bind(list)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.select_mode = ItemList.SELECT_MULTI
	list.item_selected.connect(_select)
	list.item_activated.connect(_activate_library_item)
	list.multi_selected.connect(func(index: int, is_selected: bool): _on_list_selection(list, index, is_selected))
	list.drag_failed.connect(func(message: String): _set_status(message, true))
	files_panel.add_child(list)
	active_list = list
	folder_panel = VBoxContainer.new()
	folder_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	folder_panel.size_flags_stretch_ratio = 0.7
	files_panel.add_child(folder_panel)
	var folder_toolbar := HBoxContainer.new()
	folder_panel.add_child(folder_toolbar)
	var folder_label := Label.new()
	folder_label.text = "Contents"
	folder_toolbar.add_child(folder_label)
	folder_filter = OptionButton.new()
	folder_filter.tooltip_text = "Filter the open folder or ZIP by type"
	folder_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for name in FILE_CATEGORIES:
		folder_filter.add_item(_category_label(name))
	folder_filter.item_selected.connect(func(index: int): _change_folder_category(FILE_CATEGORIES[index]))
	folder_toolbar.add_child(folder_filter)
	folder_list = LibraryList.new()
	folder_list.drag_validator = _validate_library_drag
	folder_list.tag_drag_source = _tag_drag_data.bind(folder_list)
	folder_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	folder_list.custom_minimum_size.y = 60 * editor_scale
	folder_list.select_mode = ItemList.SELECT_MULTI
	folder_list.multi_selected.connect(func(index: int, is_selected: bool): _on_list_selection(folder_list, index, is_selected))
	folder_list.focus_entered.connect(func(): _list_focus_entered(folder_list))
	folder_list.drag_failed.connect(func(message: String): _set_status(message, true))
	folder_panel.add_child(folder_list)
	folder_list.hide()
	folder_panel.hide()
	list.focus_entered.connect(func(): _list_focus_entered(list))

	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 250
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	var preview_title := Label.new()
	preview_title.text = "Preview"
	right.add_child(preview_title)
	var preview_box := MarginContainer.new()
	preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_box.clip_contents = true
	right.add_child(preview_box)
	picture = TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(220, 180)
	picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_box.add_child(picture)
	preview_message = Label.new()
	preview_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	preview_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_message.custom_minimum_size.x = 220
	preview_box.add_child(preview_message)
	font_sample = Label.new()
	font_sample.text = "Aa Bb Cc 0123456789 The quick brown fox"
	font_sample.custom_minimum_size = Vector2(220, 180)
	font_sample.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	font_sample.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	font_sample.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	font_sample.clip_text = true
	font_sample.mouse_filter = Control.MOUSE_FILTER_STOP
	font_sample.tooltip_text = "Scroll to resize font preview text"
	font_sample.add_theme_font_size_override("font_size", 64)
	font_sample.gui_input.connect(_font_gui_input)
	preview_box.add_child(font_sample)
	waveform = AudioWaveform.new()
	waveform.custom_minimum_size = Vector2(220, 180)
	waveform.seek_requested.connect(_seek_audio)
	waveform.selection_changed.connect(_update_audio_selection)
	waveform.context_requested.connect(func(position: Vector2): _open_context_menu(position, false))
	preview_box.add_child(waveform)
	waveform.hide()
	font_text = LineEdit.new()
	font_text.text = font_sample.text
	font_text.placeholder_text = "Enter font preview text"
	font_text.tooltip_text = "Edit font preview text (Ctrl+Alt+T)"
	font_text.text_changed.connect(func(text: String): font_sample.text = text)
	right.add_child(font_text)
	font_text.hide()
	audio_controls = VBoxContainer.new()
	right.add_child(audio_controls)
	audio_scroll = HScrollBar.new()
	audio_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_scroll.step = 0.0001
	audio_scroll.value_changed.connect(func(value: float): waveform.set_view_start(value))
	waveform.view_changed.connect(_update_waveform_scroll)
	audio_controls.add_child(audio_scroll)
	var transport := HBoxContainer.new()
	audio_controls.add_child(transport)
	audio_button = Button.new()
	audio_button.text = "Play"
	audio_button.tooltip_text = "Play or pause audio"
	audio_button.pressed.connect(_toggle_audio_pause)
	transport.add_child(audio_button)
	audio_stop = Button.new()
	audio_stop.text = "Stop"
	audio_stop.tooltip_text = "Stop audio (Ctrl+Alt+P)"
	audio_stop.pressed.connect(_stop_audio)
	transport.add_child(audio_stop)
	var zoom_out := Button.new()
	zoom_out.text = "-"
	zoom_out.tooltip_text = "Zoom out waveform (Ctrl+Alt+Minus)"
	zoom_out.pressed.connect(func(): waveform.zoom_by(0.5))
	transport.add_child(zoom_out)
	var zoom_in := Button.new()
	zoom_in.text = "+"
	zoom_in.tooltip_text = "Zoom in waveform (Ctrl+Alt+Plus)"
	zoom_in.pressed.connect(func(): waveform.zoom_by(2.0))
	transport.add_child(zoom_in)
	audio_time = Label.new()
	audio_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	transport.add_child(audio_time)
	var selection_controls := HBoxContainer.new()
	audio_controls.add_child(selection_controls)
	audio_extract_button = Button.new()
	audio_extract_button.text = "Extract"
	audio_extract_button.tooltip_text = "Extract selection, or the whole file if none is selected, to the library (Ctrl+Alt+Shift+E)"
	audio_extract_button.pressed.connect(_extract_audio)
	selection_controls.add_child(audio_extract_button)
	audio_selection_label = Label.new()
	audio_selection_label.text = "Whole file"
	audio_selection_label.clip_text = true
	audio_selection_label.tooltip_text = "Right-drag the waveform to select a region; otherwise the whole file is extracted."
	audio_selection_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_selection_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	selection_controls.add_child(audio_selection_label)
	audio_controls.hide()
	scene2d_container = SubViewportContainer.new()
	scene2d_container.stretch = true
	scene2d_container.custom_minimum_size = Vector2(220, 180)
	scene2d_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene2d_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scene2d_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene2d_container.resized.connect(_frame_scene2d)
	preview_box.add_child(scene2d_container)
	scene2d_viewport = SubViewport.new()
	scene2d_viewport.world_2d = World2D.new()
	scene2d_viewport.transparent_bg = true
	scene2d_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	scene2d_container.add_child(scene2d_viewport)
	scene2d_container.hide()
	model_container = SubViewportContainer.new()
	model_container.stretch = true
	model_container.custom_minimum_size = Vector2(220, 180)
	model_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	model_container.tooltip_text = "Left-drag to rotate, middle-drag to pan, scroll to zoom, click or right-click to freeze"
	model_container.gui_input.connect(_model_gui_input)
	model_container.resized.connect(_frame_model)
	preview_box.add_child(model_container)
	model_viewport = SubViewport.new()
	model_viewport.own_world_3d = true
	model_viewport.transparent_bg = false
	model_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	model_container.add_child(model_viewport)
	model_axes = ModelAxes.new()
	model_axes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_box.add_child(model_axes)
	model_axes.hide()
	model_save_button = Button.new()
	model_save_button.text = "Save GLB"
	model_save_button.tooltip_text = "Save a separate resized GLB in the project"
	model_save_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	model_save_button.disabled = true
	model_save_button.pressed.connect(_open_model_save_dialog)
	right.add_child(model_save_button)
	model_save_button.hide()
	model_controls = VBoxContainer.new()
	right.add_child(model_controls)
	model_actions = HBoxContainer.new()
	model_controls.add_child(model_actions)
	var forward_label := Label.new()
	forward_label.text = "Forward:"
	model_actions.add_child(forward_label)
	model_forward = OptionButton.new()
	model_forward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for direction in MODEL_FORWARD_DIRECTIONS:
		model_forward.add_item(direction)
	model_forward.tooltip_text = "Model's forward axis (Ctrl+Alt+U to cycle)"
	model_forward.item_selected.connect(_set_model_forward)
	model_actions.add_child(model_forward)
	model_reset = Button.new()
	model_reset.text = "Reset"
	model_reset.tooltip_text = "Reset model rotation, pan and zoom (Ctrl+Alt+0)"
	model_reset.pressed.connect(_reset_model_transform)
	model_actions.add_child(model_reset)
	model_scale_controls = HBoxContainer.new()
	model_controls.add_child(model_scale_controls)
	var scale_label := Label.new()
	scale_label.text = "Scale:"
	model_scale_controls.add_child(scale_label)
	model_scale_slider = HSlider.new()
	model_scale_slider.min_value = 0.001
	model_scale_slider.max_value = 10.0
	model_scale_slider.step = 0.001
	model_scale_slider.value = 1.0
	model_scale_slider.custom_minimum_size.x = 40
	model_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_scale_slider.tooltip_text = "Scale all axes relative to the original model"
	model_scale_slider.value_changed.connect(_change_model_scale)
	model_scale_controls.add_child(model_scale_slider)
	model_scale_input = SpinBox.new()
	model_scale_input.min_value = 0.001
	model_scale_input.max_value = 1000.0
	model_scale_input.step = 0.001
	model_scale_input.value = 1.0
	model_scale_input.suffix = "x"
	model_scale_input.tooltip_text = "Scale all axes relative to the original model"
	model_scale_input.value_changed.connect(_change_model_scale)
	model_scale_controls.add_child(model_scale_input)
	model_grid_controls = HFlowContainer.new()
	model_controls.add_child(model_grid_controls)
	model_wireframe = Button.new()
	model_wireframe.text = "Wireframe"
	model_wireframe.toggle_mode = true
	model_wireframe.tooltip_text = "Toggle wireframe overlay (Ctrl+Alt+Shift+F)"
	model_wireframe.toggled.connect(_update_model_debug)
	model_grid_controls.add_child(model_wireframe)
	model_normals = Button.new()
	model_normals.text = "Normals"
	model_normals.toggle_mode = true
	model_normals.tooltip_text = "Toggle vertex normals (Ctrl+Alt+Shift+N)"
	model_normals.toggled.connect(_update_model_debug)
	model_grid_controls.add_child(model_normals)
	model_grid_button = Button.new()
	model_grid_button.text = "Floor grid"
	model_grid_button.toggle_mode = true
	model_grid_button.tooltip_text = "Toggle floor grid (Ctrl+Alt+Shift+H)"
	model_grid_button.toggled.connect(_toggle_model_grid)
	model_grid_controls.add_child(model_grid_button)
	model_grid_units = Button.new()
	model_grid_units.text = "Metric"
	model_grid_units.toggle_mode = true
	model_grid_units.tooltip_text = "Switch between metric and imperial grid spacing"
	model_grid_units.toggled.connect(_set_model_grid_units)
	model_grid_controls.add_child(model_grid_units)
	model_grid_spacing = Label.new()
	model_grid_spacing.text = "1 mm / 1 cm / 1 m"
	model_grid_spacing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	model_controls.add_child(model_grid_spacing)
	model_background = ColorPickerButton.new()
	model_background.edit_alpha = false
	model_background.tooltip_text = "3D preview background color (Ctrl+Alt+Shift+G to focus)"
	model_background.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	model_grid_controls.add_child(model_background)
	var swatch_size := 22.0 * EditorInterface.get_editor_scale()
	model_background.custom_minimum_size = Vector2(swatch_size, swatch_size) + model_background.get_theme_stylebox("normal").get_minimum_size()
	var button_size := Vector2.ZERO
	for control in [model_wireframe, model_normals, model_grid_button, model_grid_units]:
		var minimum: Vector2 = control.get_combined_minimum_size()
		button_size = Vector2(maxf(button_size.x, minimum.x), maxf(button_size.y, minimum.y))
	for control in [model_wireframe, model_normals, model_grid_button, model_grid_units]:
		control.custom_minimum_size = button_size
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var background_color: Color = EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "model_background_color", Color.BLACK)
	background_color.a = 1.0
	model_background.color = background_color
	model_background.color_changed.connect(_set_model_background)
	model_statistics = Label.new()
	model_statistics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	model_controls.add_child(model_statistics)
	model_animation_controls = HBoxContainer.new()
	model_controls.add_child(model_animation_controls)
	previous_animation = Button.new()
	previous_animation.text = "<"
	previous_animation.tooltip_text = "Previous animation (Ctrl+Alt+B)"
	previous_animation.pressed.connect(_cycle_animation.bind(-1))
	model_animation_controls.add_child(previous_animation)
	animation_label = Label.new()
	animation_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	animation_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	animation_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	model_animation_controls.add_child(animation_label)
	next_animation = Button.new()
	next_animation.text = ">"
	next_animation.tooltip_text = "Next animation (Ctrl+Alt+N)"
	next_animation.pressed.connect(_cycle_animation.bind(1))
	model_animation_controls.add_child(next_animation)
	model_controls.hide()
	shader_overlay = Control.new()
	shader_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shader_overlay.resized.connect(_layout_shader_overlay)
	preview_box.add_child(shader_overlay)
	shader_overlay_toggle = Button.new()
	shader_overlay_toggle.text = "Uniforms"
	shader_overlay_toggle.toggle_mode = true
	shader_overlay_toggle.button_pressed = true
	shader_overlay_toggle.tooltip_text = "Show or hide shader controls"
	shader_overlay_toggle.toggled.connect(func(pressed: bool): shader_overlay_panel.visible = pressed)
	shader_overlay.add_child(shader_overlay_toggle)
	shader_overlay_panel = PanelContainer.new()
	shader_overlay.add_child(shader_overlay_panel)
	shader_scroll = ScrollContainer.new()
	shader_scroll.follow_focus = true
	shader_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	shader_overlay_panel.add_child(shader_scroll)
	shader_panel = VBoxContainer.new()
	shader_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shader_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shader_scroll.add_child(shader_panel)
	var shader_header := HBoxContainer.new()
	shader_panel.add_child(shader_header)
	var shader_title := Label.new()
	shader_title.text = "Shader uniforms"
	shader_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shader_header.add_child(shader_title)
	var shader_reset := Button.new()
	shader_reset.text = "Reset"
	shader_reset.tooltip_text = "Restore the original material parameters"
	shader_reset.pressed.connect(_reset_shader_parameters)
	_add_shader_compact_button(shader_header, shader_reset, false)
	var shader_save := Button.new()
	shader_save.text = "Save material"
	shader_save.tooltip_text = "Save a separate ShaderMaterial in the project"
	shader_save.pressed.connect(_open_shader_save_dialog)
	_add_shader_compact_button(shader_header, shader_save, false)
	shader_sample_button = Button.new()
	shader_sample_button.text = "2D sample: Checkerboard"
	shader_sample_button.tooltip_text = "Choose a texture for the canvas shader preview"
	shader_sample_button.pressed.connect(_open_shader_sample_dialog)
	_add_shader_compact_button(shader_panel, shader_sample_button, true)
	shader_texture_controls = VBoxContainer.new()
	shader_panel.add_child(shader_texture_controls)
	if ClassDB.class_has_method("EditorInspector", "create_default_inspector"):
		shader_inspector = ClassDB.call("class_call_static", "EditorInspector", "create_default_inspector")
		shader_inspector.custom_minimum_size.y = 150 * editor_scale
		shader_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shader_inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shader_panel.add_child(shader_inspector)
	else:
		shader_fallback_editors = VBoxContainer.new()
		shader_panel.add_child(shader_fallback_editors)
	shader_overlay.hide()
	player = AudioStreamPlayer.new()
	add_child(player)
	player.finished.connect(_update_audio_controls)
	info = RichTextLabel.new()
	info.fit_content = false
	info.custom_minimum_size.y = 140 * editor_scale
	info.selection_enabled = true
	info.focus_mode = Control.FOCUS_ALL
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(info)

	directory_dialog = FileDialog.new()
	directory_dialog.access = FileDialog.ACCESS_FILESYSTEM
	directory_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	directory_dialog.dir_selected.connect(_set_library)
	add_child(directory_dialog)
	destination_dialog = FileDialog.new()
	destination_dialog.access = FileDialog.ACCESS_RESOURCES
	destination_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	destination_dialog.dir_selected.connect(_set_category_destination)
	destination_dialog.visibility_changed.connect(func():
		if not destination_dialog.visible:
			destination_category = ""
	)
	add_child(destination_dialog)
	model_save_dialog = FileDialog.new()
	model_save_dialog.access = FileDialog.ACCESS_RESOURCES
	model_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	model_save_dialog.filters = PackedStringArray(["*.glb ; Binary glTF"])
	model_save_dialog.file_selected.connect(_save_scaled_model)
	add_child(model_save_dialog)
	shader_save_dialog = FileDialog.new()
	shader_save_dialog.access = FileDialog.ACCESS_RESOURCES
	shader_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	shader_save_dialog.add_filter("*.tres", "ShaderMaterial")
	shader_save_dialog.file_selected.connect(_save_shader_material)
	add_child(shader_save_dialog)
	_create_shader_sample_dialog()
	_create_settings()
	replace_dialog = ConfirmationDialog.new()
	replace_dialog.title = "Replace existing files?"
	replace_dialog.ok_button_text = "Replace"
	replace_dialog.confirmed.connect(_confirm_replace_import)
	replace_dialog.canceled.connect(func(): pending_import.clear())
	add_child(replace_dialog)
	var replace_layout := VBoxContainer.new()
	replace_dialog.add_child(replace_layout)
	var replace_warning := Label.new()
	replace_warning.text = "Replace these files? This cannot be undone."
	replace_layout.add_child(replace_warning)
	replace_files = ItemList.new()
	replace_files.custom_minimum_size = Vector2(400, 100) * editor_scale
	replace_files.size_flags_vertical = Control.SIZE_EXPAND_FILL
	replace_layout.add_child(replace_files)
	character_wizard = CharacterWizard.new()
	character_wizard.status.connect(_set_status)
	add_child(character_wizard)
	_create_context_menu()
	_create_tag_dialog()
	_create_rename_dialog()
	_create_help()
	status_dialog = AcceptDialog.new()
	status_dialog.title = "Asset Manager status"
	add_child(status_dialog)
	status_details = RichTextLabel.new()
	status_details.custom_minimum_size = Vector2(500, 300) * editor_scale
	status_details.selection_enabled = true
	status_details.focus_mode = Control.FOCUS_ALL
	status_dialog.add_child(status_details)
	library_dir = _normalize_library_path(str(EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "library_directory", "")))
	_load_glb_scales()
	_load_blacklist()
	_load_tags()
	_scan()


func _create_settings() -> void:
	var editor_settings := EditorInterface.get_editor_settings()
	model_zoom_influence = clampf(float(editor_settings.get_project_metadata("asset_manager", "model_zoom_influence", DEFAULT_ZOOM_INFLUENCE)), 0.01, 0.9)
	settings_dialog = AcceptDialog.new()
	settings_dialog.title = "Asset Manager Settings"
	settings_dialog.get_ok_button().text = "Close"
	add_child(settings_dialog)
	settings_scroll = ScrollContainer.new()
	settings_scroll.follow_focus = true
	settings_dialog.add_child(settings_scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_scroll.add_child(layout)
	var import_row := HBoxContainer.new()
	layout.add_child(import_row)
	var import_label := Label.new()
	import_label.text = "Import conflicts"
	import_row.add_child(import_label)
	import_policy = OptionButton.new()
	for name in ["Skip", "Rename copies", "Replace (confirm)"]:
		import_policy.add_item(name)
	import_policy.selected = clampi(int(editor_settings.get_project_metadata("asset_manager", "import_conflicts", ImportPolicy.SKIP)), ImportPolicy.SKIP, ImportPolicy.REPLACE)
	import_policy.item_selected.connect(func(index: int): editor_settings.set_project_metadata("asset_manager", "import_conflicts", index))
	import_row.add_child(import_policy)
	var uniform_row := HBoxContainer.new()
	layout.add_child(uniform_row)
	var uniform_label := Label.new()
	uniform_label.text = "Uniform controls visibility"
	uniform_row.add_child(uniform_label)
	uniform_visibility_slider = HSlider.new()
	uniform_visibility_slider.min_value = 0.0
	uniform_visibility_slider.max_value = 100.0
	uniform_visibility_slider.step = 1.0
	uniform_visibility_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	uniform_visibility_slider.custom_minimum_size.x = 100 * EditorInterface.get_editor_scale()
	uniform_visibility_slider.tooltip_text = "Opacity of the shader preview controls, including the Uniforms toggle."
	uniform_row.add_child(uniform_visibility_slider)
	uniform_visibility_input = SpinBox.new()
	uniform_visibility_input.suffix = "%"
	uniform_visibility_input.tooltip_text = uniform_visibility_slider.tooltip_text
	uniform_row.add_child(uniform_visibility_input)
	uniform_visibility_slider.share(uniform_visibility_input)
	uniform_visibility_slider.value = clampf(float(editor_settings.get_project_metadata("asset_manager", "uniform_controls_visibility", 1.0)), 0.0, 1.0) * 100.0
	shader_overlay.modulate.a = uniform_visibility_slider.value / 100.0
	uniform_visibility_slider.value_changed.connect(func(value: float):
		shader_overlay.modulate.a = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "uniform_controls_visibility", shader_overlay.modulate.a)
	)
	var row := HBoxContainer.new()
	layout.add_child(row)
	var label := Label.new()
	label.text = "3D zoom influence (%)"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	zoom_influence_input = SpinBox.new()
	zoom_influence_input.min_value = 1.0
	zoom_influence_input.max_value = 90.0
	zoom_influence_input.step = 1.0
	zoom_influence_input.value = model_zoom_influence * 100.0
	zoom_influence_input.tooltip_text = "Percentage of the remaining camera distance per zoom-in step."
	zoom_influence_input.value_changed.connect(func(value: float):
		model_zoom_influence = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "model_zoom_influence", model_zoom_influence)
	)
	row.add_child(zoom_influence_input)
	var rotation_row := HBoxContainer.new()
	layout.add_child(rotation_row)
	var rotation_label := Label.new()
	rotation_label.text = "3D rotation speed"
	rotation_row.add_child(rotation_label)
	rotation_speed_slider = HSlider.new()
	rotation_speed_slider.min_value = 0.0
	rotation_speed_slider.max_value = 500.0
	rotation_speed_slider.step = 1.0
	rotation_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rotation_speed_slider.custom_minimum_size.x = 100 * EditorInterface.get_editor_scale()
	rotation_speed_slider.tooltip_text = "Automatic rotation speed relative to the base speed. Zero stops automatic rotation."
	rotation_row.add_child(rotation_speed_slider)
	rotation_speed_input = SpinBox.new()
	rotation_speed_input.suffix = "%"
	rotation_speed_input.tooltip_text = rotation_speed_slider.tooltip_text
	rotation_row.add_child(rotation_speed_input)
	rotation_speed_slider.share(rotation_speed_input)
	model_rotation_speed = clampf(float(editor_settings.get_project_metadata("asset_manager", "model_rotation_speed", DEFAULT_ROTATION_SPEED)), 0.0, 5.0)
	rotation_speed_slider.value = model_rotation_speed * 100.0
	rotation_speed_slider.value_changed.connect(func(value: float):
		model_rotation_speed = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "model_rotation_speed", model_rotation_speed)
	)
	var animation_row := HBoxContainer.new()
	layout.add_child(animation_row)
	var animation_speed_label := Label.new()
	animation_speed_label.text = "3D animation speed"
	animation_row.add_child(animation_speed_label)
	animation_speed_slider = HSlider.new()
	animation_speed_slider.min_value = 0.0
	animation_speed_slider.max_value = 500.0
	animation_speed_slider.step = 1.0
	animation_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	animation_speed_slider.custom_minimum_size.x = 100 * EditorInterface.get_editor_scale()
	animation_speed_slider.tooltip_text = "Selected 3D animation speed relative to its original speed. Zero stops playback."
	animation_row.add_child(animation_speed_slider)
	animation_speed_input = SpinBox.new()
	animation_speed_input.suffix = "%"
	animation_speed_input.tooltip_text = animation_speed_slider.tooltip_text
	animation_row.add_child(animation_speed_input)
	animation_speed_slider.share(animation_speed_input)
	model_animation_speed = clampf(float(editor_settings.get_project_metadata("asset_manager", "model_animation_speed", DEFAULT_ANIMATION_SPEED)), 0.0, 5.0)
	animation_speed_slider.value = model_animation_speed * 100.0
	animation_speed_slider.value_changed.connect(func(value: float):
		model_animation_speed = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "model_animation_speed", model_animation_speed)
		_update_animation_speed()
	)
	var normal_row := HBoxContainer.new()
	layout.add_child(normal_row)
	var normal_label := Label.new()
	normal_label.text = "3D normal length"
	normal_row.add_child(normal_label)
	normal_length_slider = HSlider.new()
	normal_length_slider.min_value = 1.0
	normal_length_slider.max_value = 100.0
	normal_length_slider.step = 1.0
	normal_length_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	normal_length_slider.custom_minimum_size.x = 100 * EditorInterface.get_editor_scale()
	normal_length_slider.tooltip_text = "Normal line length as a percentage of the model's bounding radius."
	normal_row.add_child(normal_length_slider)
	normal_length_input = SpinBox.new()
	normal_length_input.suffix = "%"
	normal_length_input.tooltip_text = normal_length_slider.tooltip_text
	normal_row.add_child(normal_length_input)
	normal_length_slider.share(normal_length_input)
	model_normal_length = clampf(float(editor_settings.get_project_metadata("asset_manager", "model_normal_length", DEFAULT_NORMAL_LENGTH)), 0.01, 1.0)
	normal_length_slider.value = model_normal_length * 100.0
	normal_length_slider.value_changed.connect(func(value: float):
		model_normal_length = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "model_normal_length", model_normal_length)
		if is_instance_valid(model_debug):
			model_debug.set_normal_length(_normal_world_length())
	)
	var volume_row := HBoxContainer.new()
	layout.add_child(volume_row)
	var volume_label := Label.new()
	volume_label.text = "Sound preview volume"
	volume_row.add_child(volume_label)
	volume_slider = HSlider.new()
	volume_slider.min_value = 0.0
	volume_slider.max_value = 100.0
	volume_slider.step = 1.0
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.custom_minimum_size.x = 100 * EditorInterface.get_editor_scale()
	volume_slider.tooltip_text = "Volume for Asset Manager sound previews."
	volume_row.add_child(volume_slider)
	volume_input = SpinBox.new()
	volume_input.suffix = "%"
	volume_input.tooltip_text = volume_slider.tooltip_text
	volume_row.add_child(volume_input)
	volume_slider.share(volume_input)
	volume_slider.value = clampf(float(editor_settings.get_project_metadata("asset_manager", "preview_volume", DEFAULT_PREVIEW_VOLUME)), 0.0, 1.0) * 100.0
	player.volume_linear = volume_slider.value / 100.0
	volume_slider.value_changed.connect(func(value: float):
		player.volume_linear = value / 100.0
		editor_settings.set_project_metadata("asset_manager", "preview_volume", player.volume_linear)
	)
	var separator := HSeparator.new()
	layout.add_child(separator)
	donation_button = Button.new()
	donation_button.text = "Donate"
	donation_button.tooltip_text = "Open the Stripe donation page in your browser"
	donation_button.custom_minimum_size.y = 42 * EditorInterface.get_editor_scale()
	donation_button.add_theme_font_size_override("font_size", int(18 * EditorInterface.get_editor_scale()))
	donation_button.add_theme_color_override("font_color", Color.WHITE)
	donation_button.add_theme_color_override("font_hover_color", Color.WHITE)
	donation_button.add_theme_color_override("font_pressed_color", Color.WHITE)
	donation_style = StyleBoxFlat.new()
	donation_style.bg_color = Color(0.35, 0.24, 0.78)
	donation_style.border_color = Color(0.95, 0.75, 0.25)
	donation_style.set_border_width_all(2)
	donation_style.set_corner_radius_all(7)
	donation_button.add_theme_stylebox_override("normal", donation_style)
	var hover_style := donation_style.duplicate() as StyleBoxFlat
	hover_style.bg_color = Color(0.48, 0.36, 0.95)
	donation_button.add_theme_stylebox_override("hover", hover_style)
	var pressed_style := donation_style.duplicate() as StyleBoxFlat
	pressed_style.bg_color = Color(0.25, 0.16, 0.58)
	donation_button.add_theme_stylebox_override("pressed", pressed_style)
	donation_button.pressed.connect(_open_donations)
	layout.add_child(donation_button)
	var donation_message := Label.new()
	donation_message.text = "Please Help Me Get A New Computer"
	donation_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	donation_message.clip_text = true
	donation_message.tooltip_text = donation_message.text
	layout.add_child(donation_message)
	settings_dialog.visibility_changed.connect(_update_donation_animation)


func _show_settings() -> void:
	settings_scroll.scroll_vertical = 0
	var desired := Vector2i(450, 410) * EditorInterface.get_editor_scale()
	if settings_dialog.is_embedded():
		settings_dialog.popup_centered_clamped(desired, 0.85)
	else:
		var usable := DisplayServer.screen_get_usable_rect(get_window().current_screen)
		var available := Vector2i(Vector2(usable.size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		settings_dialog.popup(Rect2i(usable.position + (usable.size - popup_size) / 2, popup_size))
	zoom_influence_input.get_line_edit().grab_focus()


func _update_donation_animation() -> void:
	if donation_tween != null and donation_tween.is_valid():
		donation_tween.kill()
	donation_tween = null
	donation_style.bg_color = Color(0.35, 0.24, 0.78)
	if settings_dialog.visible:
		donation_tween = settings_dialog.create_tween().set_loops()
		donation_tween.tween_property(donation_style, "bg_color", Color(0.53, 0.36, 0.97), 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		donation_tween.tween_property(donation_style, "bg_color", Color(0.35, 0.24, 0.78), 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _open_donations() -> void:
	var error := OS.shell_open(DONATION_URL)
	if error != OK:
		var message := "Could not open the donation page: %s\n%s" % [error_string(error), DONATION_URL]
		_set_status(message, true)
		status_details.text = message
		status_dialog.popup_centered()


func _create_context_menu() -> void:
	context_menu = PopupMenu.new()
	add_child(context_menu)
	context_menu.id_pressed.connect(_context_action)
	tag_menu = PopupMenu.new()
	tag_menu.name = "TagMenu"
	context_menu.add_child(tag_menu)
	tag_menu.id_pressed.connect(_tag_menu_action)


func _populate_context_menu() -> void:
	context_menu.clear()
	context_menu.add_submenu_item("Tag selected files", "TagMenu", MenuAction.TAGS)
	_populate_tag_menu()
	context_menu.add_item("Create tag...", MenuAction.CREATE_TAG)
	context_menu.add_separator()
	context_menu.add_item("Choose library... (Ctrl+Alt+L)", MenuAction.CHOOSE_LIBRARY)
	context_menu.add_item("Refresh library (F5)", MenuAction.REFRESH)
	if _active_category() in ["Folders", "ZIP"] or _can_view_special_archive():
		context_menu.add_item("View folder / ZIP files (Ctrl+Alt+O)", MenuAction.VIEW_FILES)
	if is_instance_valid(preview_model):
		context_menu.add_item("Create character... (Ctrl+Alt+Q)", MenuAction.CREATE_CHARACTER)
	context_menu.add_separator()
	context_menu.add_item("Select all shown (Ctrl+Alt+A)", MenuAction.SELECT_ALL)
	context_menu.add_item("Rename selected... (F2)", MenuAction.RENAME)
	context_menu.add_item("Blacklist selected files", MenuAction.BLACKLIST)
	context_menu.add_item("Remove from blacklist (Ctrl+Alt+Shift+B)", MenuAction.UNBLACKLIST)
	context_menu.add_item("Set category destination folder... (Ctrl+Alt+D)", MenuAction.SET_DESTINATION)
	context_menu.add_item("Copy selected to category folder (Ctrl+Alt+C)", MenuAction.COPY_SELECTED)
	context_menu.add_item("Copy all shown to category folder (Ctrl+Alt+Shift+C)", MenuAction.COPY_ALL)
	context_menu.add_item("Copy selected to project root (Ctrl+Alt+R)", MenuAction.COPY_ROOT)
	context_menu.add_item("Copy selected to FileSystem folder (Ctrl+Alt+F)", MenuAction.COPY_FILESYSTEM)
	if player.stream != null:
		context_menu.add_separator()
		context_menu.add_item("Stop audio (Ctrl+Alt+P)" if player.has_stream_playback() else "Play audio (Ctrl+Alt+P)", MenuAction.PLAY_AUDIO)
		if player.stream is AudioStreamWAV or player.stream is AudioStreamOggVorbis or player.stream is AudioStreamMP3:
			context_menu.add_item("Extract to project", MenuAction.EXTRACT_PROJECT)


func _create_tag_dialog() -> void:
	tag_dialog = ConfirmationDialog.new()
	tag_dialog.title = "Create tag"
	tag_dialog.ok_button_text = "Create"
	tag_dialog.dialog_hide_on_ok = false
	add_child(tag_dialog)
	var layout := VBoxContainer.new()
	tag_dialog.add_child(layout)
	tag_input = LineEdit.new()
	tag_input.placeholder_text = "Tag name"
	tag_input.custom_minimum_size.x = 280 * EditorInterface.get_editor_scale()
	layout.add_child(tag_input)
	tag_error = Label.new()
	tag_error.clip_text = true
	tag_error.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(tag_error)
	tag_input.text_submitted.connect(func(_text: String): _create_tag())
	tag_dialog.confirmed.connect(_create_tag)


func _create_rename_dialog() -> void:
	rename_dialog = ConfirmationDialog.new()
	rename_dialog.title = "Rename selected files"
	rename_dialog.ok_button_text = "Rename"
	rename_dialog.dialog_hide_on_ok = false
	add_child(rename_dialog)
	var layout := VBoxContainer.new()
	rename_dialog.add_child(layout)
	var instructions := Label.new()
	instructions.text = "{name}: original name; {n}: sequence number.\nExtensions stay; project references are not updated."
	instructions.clip_text = true
	instructions.tooltip_text = instructions.text
	layout.add_child(instructions)
	rename_template = LineEdit.new()
	rename_template.custom_minimum_size.x = 400 * EditorInterface.get_editor_scale()
	rename_template.placeholder_text = "e.g. {name}_{n}"
	layout.add_child(rename_template)
	rename_preview = ItemList.new()
	rename_preview.custom_minimum_size.y = 90 * EditorInterface.get_editor_scale()
	rename_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(rename_preview)
	rename_error = Label.new()
	rename_error.clip_text = true
	rename_error.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(rename_error)
	rename_template.text_changed.connect(func(_text: String): _update_rename_preview())
	rename_dialog.confirmed.connect(_rename_selected)


func _create_help() -> void:
	help_dialog = KeyboardHelp.new()
	help_dialog.title = "Asset Manager keyboard shortcuts"
	add_child(help_dialog)
	help_text = RichTextLabel.new()
	help_text.fit_content = false
	help_text.scroll_active = true
	help_text.selection_enabled = true
	help_text.focus_mode = Control.FOCUS_ALL
	help_dialog.add_child(help_text)
	help_dialog.get_ok_button().text = "Close"


func _show_help() -> void:
	help_text.text = (
		"Navigation\n"
		+ "Ctrl+Alt+G: open and focus Asset Manager from the editor\n"
		+ "Up / Down: select and preview an item\n"
		+ "Shift+Up / Down: extend or shrink the selection\n"
		+ "Categories: select a category or expand it to select a file type\n"
		+ "Ctrl+Alt+Left / Right: cycle categories\n"
		+ "Ctrl+Alt+Shift+Left / Right: resize the panes\n"
		+ "Ctrl+Alt+I: focus files    Ctrl+Alt+Shift+I: focus categories\n"
		+ "Ctrl+Alt+S: focus search\n"
		+ "Ctrl+Alt+W: open Asset Manager settings\n"
		+ "Ctrl+Alt+O: view selected folder / ZIP files    Ctrl+Alt+J: focus files\n"
		+ "Ctrl+Alt+K: switch between file viewers\n"
		+ "Ctrl+Alt+V: show / hide information\n"
		+ "Ctrl+Alt+M or Shift+F10: open the actions menu\n\n"
		+ "Actions\n"
		+ "Ctrl+Alt+L: choose library    F5: refresh\n"
		+ "Ctrl+Alt+A: select all shown    Ctrl+Alt+D: set category folder\n"
		+ "F2: rename selected library files (not ZIP entries)\n"
		+ "Right-click: Create tag; Enter creates it and tags selected files\n"
		+ "Right-click files: Tag selected files; or drag files onto a tag\n"
		+ "Show hidden: reveal blacklisted files without removing them\n"
		+ "Ctrl+Alt+Shift+B: remove selected files from blacklist\n"
		+ "Ctrl+Alt+C: copy selected to category folder\n"
		+ "Ctrl+Alt+Shift+C: copy all shown to category folder (not ZIP entries)\n"
		+ "Ctrl+Alt+R: copy selected to project root\n"
		+ "Ctrl+Alt+F: copy selected to FileSystem folder\n"
		+ "ZIP: select entries and use a copy action; dragging is unavailable\n"
		+ "Ctrl+Alt+E: show status details\n"
		+ "F1 or Ctrl+Alt+H: open this help    Escape: close help\n"
	)
	if player.stream != null:
		help_text.text += (
		"\nAudio\n"
		+ "Ctrl+Alt+P: play / stop audio\n"
		)
	if waveform.visible:
		help_text.text += (
		"Audio waveform: click / drag to scrub, scroll to zoom\n"
		+ "Ctrl+Alt+Plus / Minus: zoom waveform    Ctrl+Alt+0: reset zoom\n"
		+ "Ctrl+Alt+Comma / Period: seek audio backward / forward 5 seconds\n"
		+ "Ctrl+Alt+Shift+J / K: pan waveform    Ctrl+Alt+Shift+P: play / pause\n"
		)
	if player.stream is AudioStreamWAV or player.stream is AudioStreamOggVorbis or player.stream is AudioStreamMP3:
		help_text.text += "Right-drag waveform: select an audio region\nMiddle-drag waveform: move the selection\nCtrl+Alt+Shift+E: extract selection or whole file to the library\nRight-click: Extract to project (FileSystem folder)\n"
	if font_text.visible:
		help_text.text += "\nFont\nCtrl+Alt+T: focus font preview text\nFont preview: scroll or Ctrl+Alt+Plus / Minus to resize text\n"
	if is_instance_valid(preview_model):
		help_text.text += (
		"\n3D model\n"
		+ "Ctrl+Alt+Q: create character from the selected 3D model\n"
		+ "Ctrl+Alt+B / N: previous / next 3D animation\n"
		+ "Ctrl+Alt+U: cycle 3D model forward direction\n"
		+ "Ctrl+Alt+Shift+F / N: toggle 3D wireframe / normals\n"
		+ "Ctrl+Alt+Shift+G: focus the 3D background color picker\n"
		+ "Ctrl+Alt+Space: freeze / resume the 3D preview\n"
		+ "Ctrl+Alt+Shift+W/A/S/D: rotate 3D model\n"
		+ "Ctrl+Alt+= / Plus / Minus: zoom    Ctrl+Alt+0: reset view\n"
		+ "3D mouse: left-drag rotates, middle-drag pans, scroll zooms, click or right-click freezes/resumes\n"
		)
	if is_instance_valid(model_grid):
		help_text.text += "\nCtrl+Alt+Shift+H: toggle 3D floor grid\n"
	help_text.text += "\nOn macOS, use Command instead of Ctrl."
	var desired := Vector2i(610, 460) * EditorInterface.get_editor_scale()
	if help_dialog.is_embedded():
		help_dialog.popup_centered_clamped(desired, 0.85)
	else:
		var usable := DisplayServer.screen_get_usable_rect(get_window().current_screen)
		var available := Vector2i(Vector2(usable.size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		help_dialog.popup(Rect2i(usable.position + (usable.size - popup_size) / 2, popup_size))
	help_text.scroll_to_line(0)
	help_text.grab_focus()


func focus_library() -> void:
	if is_visible_in_tree() and not help_dialog.visible:
		list.grab_focus()


func has_open_dialog() -> bool:
	return context_menu.visible or tag_dialog.visible or directory_dialog.visible or destination_dialog.visible or model_save_dialog.visible or shader_save_dialog.visible or help_dialog.visible or status_dialog.visible or settings_dialog.visible or rename_dialog.visible or replace_dialog.visible or model_background.get_popup().visible or character_wizard.has_open_dialog()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if has_open_dialog():
		return
	if event is InputEventKey:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null and is_ancestor_of(focus) and _handle_key(event as InputEventKey, focus):
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if mouse.pressed and (list.get_global_rect().has_point(mouse.position) or (folder_list.visible and folder_list.get_global_rect().has_point(mouse.position))):
		range_anchor = -1
	if not mouse.pressed or mouse.button_index != MOUSE_BUTTON_RIGHT:
		return
	if model_container.is_visible_in_tree() and model_container.get_global_rect().has_point(mouse.position):
		return
	if waveform.is_visible_in_tree() and waveform.get_global_rect().has_point(mouse.position):
		return
	if not get_global_rect().has_point(mouse.position) or search.get_global_rect().has_point(mouse.position) or (font_text.is_visible_in_tree() and font_text.get_global_rect().has_point(mouse.position)):
		return
	_open_context_menu(mouse.position)
	get_viewport().set_input_as_handled()


func _open_context_menu(position: Vector2, select_at_position: bool = true) -> void:
	var target := active_list
	if select_at_position and folder_list.visible and folder_list.get_global_rect().has_point(position):
		target = folder_list
	elif select_at_position and list.get_global_rect().has_point(position):
		target = list
	if select_at_position and target.get_global_rect().has_point(position):
		_activate_list(target)
		var local_position := target.get_global_transform_with_canvas().affine_inverse() * position
		var index := target.get_item_at_position(local_position, true)
		if index >= 0:
			if not target.is_selected(index):
				target.select(index, true)
			if target.get_item_metadata(index) != selected:
				_select(index)
			else:
				_update_library_count()
	var has_selection := not active_list.get_selected_items().is_empty()
	var folders_active := _active_category() == "Folders"
	var browsable := _active_category() in ["Folders", "ZIP"] or _can_view_special_archive()
	var zip_entries := _zip_view_open() and active_list == folder_list
	_populate_context_menu()
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.REFRESH), library_dir.is_empty())
	if browsable:
		context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.VIEW_FILES), not has_selection)
	if is_instance_valid(preview_model):
		context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.CREATE_CHARACTER), not has_selection)
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.SELECT_ALL), active_list.item_count == 0)
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.RENAME), not has_selection or _active_category() == "Folders" or zip_entries)
	var has_blocked := false
	var has_unblocked := false
	if not folders_active:
		for selected_index in active_list.get_selected_items():
			var path := str(active_list.get_item_metadata(selected_index))
			if _is_blacklisted(path, zip_entries):
				has_blocked = true
			else:
				has_unblocked = true
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.BLACKLIST), not has_unblocked or not blacklist_error.is_empty())
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.UNBLACKLIST), not has_blocked or not blacklist_error.is_empty())
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.TAGS), not has_selection or folders_active or tag_menu_names.is_empty() or not tags_error.is_empty())
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.CREATE_TAG), library_dir.is_empty() or not tags_error.is_empty())
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.SET_DESTINATION), folders_active)
	context_menu.set_item_disabled(context_menu.get_item_index(MenuAction.COPY_ALL), active_list.item_count == 0 or folders_active or zip_entries)
	for id in [MenuAction.COPY_SELECTED, MenuAction.COPY_ROOT, MenuAction.COPY_FILESYSTEM]:
		context_menu.set_item_disabled(context_menu.get_item_index(id), not has_selection or folders_active)
	var extract_index := context_menu.get_item_index(MenuAction.EXTRACT_PROJECT)
	if extract_index >= 0:
		context_menu.set_item_disabled(extract_index, extraction != null)
	var local_position := get_global_transform_with_canvas().affine_inverse() * position
	context_menu.position = Vector2i(get_screen_position() + local_position)
	context_menu.reset_size()
	context_menu.popup()


func _context_action(id: int) -> void:
	match id:
		MenuAction.CHOOSE_LIBRARY: _choose_library()
		MenuAction.REFRESH: _scan()
		MenuAction.SELECT_ALL: _select_all()
		MenuAction.SET_DESTINATION: _choose_destination()
		MenuAction.COPY_SELECTED: _copy_to_category()
		MenuAction.COPY_ALL: _copy_all_to_category()
		MenuAction.COPY_ROOT: _copy_to("res://")
		MenuAction.COPY_FILESYSTEM: _copy_to_current_directory()
		MenuAction.PLAY_AUDIO: _toggle_playback()
		MenuAction.VIEW_FILES: _view_folder_files()
		MenuAction.CREATE_CHARACTER: _open_character_wizard()
		MenuAction.RENAME: _open_rename_dialog()
		MenuAction.EXTRACT_PROJECT: _extract_audio(true)
		MenuAction.BLACKLIST: _set_selected_blacklisted(true)
		MenuAction.UNBLACKLIST: _set_selected_blacklisted(false)
		MenuAction.CREATE_TAG: _open_tag_dialog()


func _choose_library() -> void:
	directory_dialog.popup_centered_ratio(0.75)


func _open_rename_dialog() -> void:
	if _active_category() == "Folders":
		_set_status("Select files, not folders, to rename.", true)
		return
	if _zip_view_open() and active_list == folder_list:
		_set_status("ZIP entries cannot be renamed. Import them first to rename the copies.", true)
		return
	rename_paths.clear()
	for index in active_list.get_selected_items():
		rename_paths.append(str(active_list.get_item_metadata(index)))
	if rename_paths.is_empty():
		_set_status("Select files to rename.", true)
		return
	rename_template.text = rename_paths[0].get_file().get_basename() if rename_paths.size() == 1 else "{name}_{n}"
	_update_rename_preview()
	var desired := Vector2i(480, 300) * EditorInterface.get_editor_scale()
	if rename_dialog.is_embedded():
		rename_dialog.popup_centered_clamped(desired, 0.85)
	else:
		var usable := DisplayServer.screen_get_usable_rect(get_window().current_screen)
		var available := Vector2i(Vector2(usable.size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		rename_dialog.popup(Rect2i(usable.position + (usable.size - popup_size) / 2, popup_size))
	rename_template.grab_focus()
	rename_template.select_all()


func _set_rename_error(message: String) -> void:
	rename_error.text = message
	rename_error.tooltip_text = message


func _rename_filename(source: String, index: int) -> String:
	var original := source.get_file()
	var stem := rename_template.text.replace("{n}", str(index + 1)).replace("{name}", original.get_basename())
	var extension := original.get_extension()
	return stem + ("." + extension if not extension.is_empty() else "")


func _rename_targets() -> Dictionary:
	var targets: Array[String] = []
	var seen: Dictionary = {}
	for index in rename_paths.size():
		var source := rename_paths[index]
		if not FileAccess.file_exists(source):
			return {"error": "File no longer exists: " + source}
		var filename := _rename_filename(source, index)
		var stem := filename.get_basename()
		var device_name := filename.get_slice(".", 0).to_upper()
		if stem.is_empty() or stem.begins_with(".") or not filename.is_valid_filename() or filename.ends_with(".") or filename.ends_with(" ") or device_name in ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"]:
			return {"error": "Invalid file name: " + filename}
		var target := source.get_base_dir().path_join(filename)
		var key := target.to_lower() if OS.get_name() in ["Windows", "macOS"] else target
		if seen.has(key):
			return {"error": "Multiple files would have the same name: " + target}
		seen[key] = true
		if target != source and (FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target)):
			return {"error": "Destination already exists: " + target}
		targets.append(target)
	return {"targets": targets}


func _update_rename_preview() -> void:
	rename_preview.clear()
	for index in rename_paths.size():
		var source := rename_paths[index]
		var filename := _rename_filename(source, index)
		rename_preview.add_item("%s  ->  %s" % [source.get_file(), filename])
		rename_preview.set_item_tooltip(index, "%s\n%s" % [source, source.get_base_dir().path_join(filename)])
	var result := _rename_targets()
	_set_rename_error(str(result.get("error", "")))


func _rename_selected() -> void:
	var result := _rename_targets()
	if result.has("error"):
		_set_rename_error(result["error"])
		return
	var targets: Array = result["targets"]
	var renamed := 0
	var problems: Array[String] = []
	var remaining: Array[String] = []
	var changed_blacklist := blacklist.duplicate(true)
	var library: Dictionary = changed_blacklist.get(_glb_library_root(), {})
	var blacklist_changed := false
	var changed_tags := tags.duplicate(true)
	var library_tags: Dictionary = changed_tags.get(_glb_library_root(), {})
	var tags_changed := false
	for index in rename_paths.size():
		var source := rename_paths[index]
		var target: String = targets[index]
		if source == target:
			remaining.append(source)
			continue
		var error := DirAccess.rename_absolute(source, target)
		if error != OK:
			problems.append("%s: %s" % [source, error_string(error)])
			remaining.append(source)
		else:
			renamed += 1
			remaining.append(target)
			if not library.is_empty():
				var old_key := _glb_relative_path(source)
				var new_key := _glb_relative_path(target)
				if library["files"].erase(old_key):
					library["files"][new_key] = true
					blacklist_changed = true
				if library["archives"].has(old_key):
					library["archives"][new_key] = library["archives"][old_key]
					library["archives"].erase(old_key)
					blacklist_changed = true
			var old_tag_key := _glb_relative_path(source)
			var new_tag_key := _glb_relative_path(target)
			for name in library_tags:
				var tag: Dictionary = library_tags[name]
				if tag["files"].erase(old_tag_key):
					tag["files"][new_tag_key] = true
					tags_changed = true
				if tag["archives"].has(old_tag_key):
					tag["archives"][new_tag_key] = tag["archives"][old_tag_key]
					tag["archives"].erase(old_tag_key)
					tags_changed = true
	rename_dialog.hide()
	if blacklist_changed:
		blacklist = changed_blacklist
		var blacklist_save_error := _save_blacklist(changed_blacklist)
		if not blacklist_save_error.is_empty():
			problems.append(blacklist_save_error + "; renamed blacklist entries are only updated for this session.")
	if tags_changed:
		tags = changed_tags
		var tags_save_error := _save_tags(changed_tags)
		if not tags_save_error.is_empty():
			problems.append(tags_save_error + "; renamed tag entries are only updated for this session.")
	if renamed > 0:
		var was_folder_view := active_list == folder_list
		EditorInterface.get_resource_filesystem().scan()
		_scan()
		if was_folder_view and folder_list.visible:
			_activate_list(folder_list)
		for index in active_list.item_count:
			if active_list.get_item_metadata(index) in remaining:
				active_list.select(index, false)
		var indices := active_list.get_selected_items()
		if not indices.is_empty():
			_select(indices[0])
	var message := "Renamed %d of %d files." % [renamed, rename_paths.size()]
	if not problems.is_empty():
		message += "\n" + "\n".join(problems)
	_set_status(message, not problems.is_empty())


func _open_character_wizard() -> void:
	if not is_instance_valid(preview_model) or selected.is_empty():
		_set_status("Select a 3D model with a visible preview to create a character.", true)
		return
	var bounds := _character_model_bounds(preview_model)
	if bounds.is_empty():
		_set_status("The model has no measurable visible mesh geometry for character sizing.", true)
		return
	var combined := bounds[0]
	for index in range(1, bounds.size()):
		combined = combined.merge(bounds[index])
	character_wizard.open_for(preview_model, selected, model_animations, model_forward.selected, combined.get_center(), combined.size, _character_model_bounds)


func _character_model_bounds(model: Node) -> Array[AABB]:
	var bounds: Array[AABB] = []
	_collect_mesh_bounds(model, Transform3D.IDENTITY, bounds, true)
	return bounds


func _handle_key(key: InputEventKey, focus: Control) -> bool:
	if not key.pressed:
		return false
	if (focus == list or focus == folder_list) and key.keycode in [KEY_UP, KEY_DOWN] and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed:
		_move_selection(-1 if key.keycode == KEY_UP else 1, key.shift_pressed)
		return true
	var scale_input_focused := focus == model_scale_slider or model_scale_input.is_ancestor_of(focus) or focus == model_scale_input
	if focus != search and focus != font_text and focus != category_tree and focus != library_path_option and not scale_input_focused and key.keycode in [KEY_LEFT, KEY_RIGHT] and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed and not key.shift_pressed:
		_cycle_tab(-1 if key.keycode == KEY_LEFT else 1)
		return true
	if key.echo:
		return false
	if key.keycode == KEY_F1 and not key.ctrl_pressed and not key.alt_pressed and not key.shift_pressed and not key.meta_pressed:
		_show_help()
		return true
	if key.keycode == KEY_F10 and key.shift_pressed and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed:
		_open_keyboard_menu()
		return true
	if key.keycode == KEY_F5 and not key.ctrl_pressed and not key.alt_pressed and not key.shift_pressed and not key.meta_pressed:
		_context_action(MenuAction.REFRESH)
		return true
	if key.keycode == KEY_F2 and focus in [list, folder_list] and not key.ctrl_pressed and not key.alt_pressed and not key.shift_pressed and not key.meta_pressed:
		_open_rename_dialog()
		return true
	if not key.is_command_or_control_pressed() or not key.alt_pressed:
		return false
	if key.shift_pressed:
		match key.keycode:
			KEY_C: _context_action(MenuAction.COPY_ALL)
			KEY_B: _context_action(MenuAction.UNBLACKLIST)
			KEY_LEFT: split.split_offset -= int(24 * EditorInterface.get_editor_scale())
			KEY_RIGHT: split.split_offset += int(24 * EditorInterface.get_editor_scale())
			KEY_W: _rotate_model(Vector2(0, -20))
			KEY_A: _rotate_model(Vector2(-20, 0))
			KEY_S: _rotate_model(Vector2(0, 20))
			KEY_D: _rotate_model(Vector2(20, 0))
			KEY_J: _pan_waveform(-1.0)
			KEY_K: _pan_waveform(1.0)
			KEY_I: category_tree.grab_focus()
			KEY_P: _toggle_audio_pause()
			KEY_E: _extract_audio()
			KEY_F:
				if model_container.visible:
					model_wireframe.button_pressed = not model_wireframe.button_pressed
			KEY_N:
				if model_container.visible:
					model_normals.button_pressed = not model_normals.button_pressed
			KEY_H:
				if is_instance_valid(model_grid):
					model_grid_button.button_pressed = not model_grid_button.button_pressed
			KEY_G:
				if model_container.visible:
					model_background.grab_focus()
				else:
					_set_status("Select a 3D model to change the preview background.")
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: _zoom_preview(1.0)
			_: return false
		return true
	match key.keycode:
		KEY_L: _context_action(MenuAction.CHOOSE_LIBRARY)
		KEY_A: _context_action(MenuAction.SELECT_ALL)
		KEY_D: _context_action(MenuAction.SET_DESTINATION)
		KEY_C: _context_action(MenuAction.COPY_SELECTED)
		KEY_R: _context_action(MenuAction.COPY_ROOT)
		KEY_F: _context_action(MenuAction.COPY_FILESYSTEM)
		KEY_P: _context_action(MenuAction.PLAY_AUDIO)
		KEY_COMMA: _seek_audio_relative(-5.0)
		KEY_PERIOD: _seek_audio_relative(5.0)
		KEY_H: _show_help()
		KEY_M: _open_keyboard_menu()
		KEY_I: list.grab_focus()
		KEY_J:
			if folder_list.visible:
				folder_list.grab_focus()
			else:
				_set_status("Open a folder or ZIP archive first.", true)
		KEY_K:
			if folder_list.visible:
				if active_list == folder_list:
					list.grab_focus()
				else:
					folder_list.grab_focus()
			else:
				_set_status("Open a folder or ZIP archive first.", true)
		KEY_O: _view_folder_files()
		KEY_Q: _open_character_wizard()
		KEY_B: _cycle_animation(-1)
		KEY_N: _cycle_animation(1)
		KEY_U: _cycle_model_forward()
		KEY_W: _show_settings()
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: _zoom_preview(1.0)
		KEY_MINUS, KEY_KP_SUBTRACT: _zoom_preview(-1.0)
		KEY_0:
			if waveform.is_visible_in_tree():
				waveform.reset_zoom()
			else:
				_reset_model_transform()
		KEY_SPACE: _toggle_model_freeze()
		KEY_S: search.grab_focus()
		KEY_T:
			if font_text.is_visible_in_tree():
				font_text.grab_focus()
			else:
				_set_status("Select a font to edit preview text.")
		KEY_E:
			status_details.text = status_message
			status_dialog.popup_centered()
		KEY_V: info_toggle.button_pressed = not info_toggle.button_pressed
		KEY_LEFT: _cycle_tab(-1)
		KEY_RIGHT: _cycle_tab(1)
		_: return false
	return true


func _cycle_tab(direction: int) -> void:
	_change_category(CATEGORIES[posmod(CATEGORIES.find(category) + direction, CATEGORIES.size())])


func _active_category() -> String:
	if folder_list != null and folder_list.visible and active_list == folder_list:
		return "Other" if folder_category == "ZIP" else folder_category
	return category


func _move_selection(direction: int, extend: bool) -> void:
	var target := active_list
	if target.item_count == 0:
		return
	var current := -1
	for index in target.item_count:
		if target.get_item_metadata(index) == selected and target.is_selected(index):
			current = index
			break
	var next := 0 if current < 0 else clampi(current + direction, 0, target.item_count - 1)
	if extend:
		if range_anchor < 0:
			range_anchor = current if current >= 0 else next
			range_base = target.get_selected_items()
		target.select(next, true)
		for index in range_base:
			target.select(index, false)
		for index in range(mini(range_anchor, next), maxi(range_anchor, next) + 1):
			target.select(index, false)
	else:
		range_anchor = -1
		target.select(next, true)
	target.ensure_current_is_visible()
	if selected != target.get_item_metadata(next):
		_select(next)
	else:
		_update_library_count()


func _open_keyboard_menu() -> void:
	var position := active_list.get_global_rect().position + Vector2(8, 8)
	for index in active_list.get_selected_items():
		if active_list.get_item_metadata(index) == selected:
			position = active_list.get_global_transform_with_canvas() * active_list.get_item_rect(index).get_center()
			break
	_open_context_menu(position, false)


func _normalize_library_path(path: String) -> String:
	if path.is_empty():
		return ""
	return (path.replace("\\", "/") if OS.get_name() == "Windows" else path).simplify_path()


func _set_library(path: String) -> void:
	_close_folder_files()
	library_dir = _normalize_library_path(path)
	shader_sample_texture = null
	shader_sample_name = "Checkerboard"
	if not _library_tags().has(selected_tag):
		selected_tag = ""
	EditorInterface.get_editor_settings().set_project_metadata("asset_manager", "library_directory", library_dir)
	var recent: Array = EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "recent_libraries", [])
	recent.erase(library_dir)
	recent.push_front(library_dir)
	if recent.size() > 10:
		recent.resize(10)
	EditorInterface.get_editor_settings().set_project_metadata("asset_manager", "recent_libraries", recent)
	_scan()


func _update_library_path_option() -> void:
	library_path_option.clear()
	var seen: Dictionary = {}
	if library_dir.is_empty():
		library_path_option.add_item("No library selected")
		library_path_option.set_item_disabled(0, true)
	else:
		library_path_option.add_item(library_dir)
		library_path_option.set_item_metadata(0, library_dir)
		library_path_option.set_item_tooltip(0, library_dir)
		seen[library_dir] = true
	var recent: Array = EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "recent_libraries", [])
	for value in recent:
		var path := str(value)
		if path.is_empty() or seen.has(path):
			continue
		library_path_option.add_item(path)
		var index := library_path_option.item_count - 1
		library_path_option.set_item_metadata(index, path)
		library_path_option.set_item_tooltip(index, path)
		seen[path] = true
	library_path_option.add_separator()
	library_path_option.add_item("Choose library...")
	library_path_option.set_item_metadata(library_path_option.item_count - 1, {"browse": true})
	library_path_option.select(0)
	library_path_option.tooltip_text = "Library path and recent libraries" + ("\n" + library_dir if not library_dir.is_empty() else "")


func _library_path_selected(index: int) -> void:
	var choice: Variant = library_path_option.get_item_metadata(index)
	if choice is Dictionary:
		_update_library_path_option()
		_choose_library()
		return
	if not choice is String or choice.is_empty():
		_update_library_path_option()
		return
	if not DirAccess.dir_exists_absolute(choice):
		_update_library_path_option()
		_set_status("Recent library is unavailable: " + choice, true)
		return
	if choice != library_dir:
		_set_library(choice)


func _bookmark_current() -> Dictionary:
	var bookmark := {"library": library_dir, "path": selected, "category": category, "viewed": viewed_folder if active_list == folder_list else ""}
	if not category_extension.is_empty():
		bookmark["extension"] = category_extension
	if category == "Tags" and not selected_tag.is_empty():
		bookmark["tag"] = selected_tag
	return bookmark


func _populate_bookmarks() -> void:
	var popup := bookmarks_button.get_popup()
	popup.clear()
	var current := _bookmark_current()
	var favorites: Array = EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "favorites", [])
	popup.add_item("Remove current favorite" if current in favorites else "Add current to favorites", 0)
	popup.set_item_disabled(0, library_dir.is_empty())
	popup.add_separator("Favorites")
	for index in favorites.size():
		var favorite: Dictionary = favorites[index]
		var path := str(favorite.get("path", ""))
		popup.add_item(path.get_file() if not path.is_empty() else str(favorite.get("library", "")), index + 1)
		popup.set_item_tooltip(popup.item_count - 1, str(favorite.get("library", "")) + "\n" + path)
	popup.add_separator("Recent libraries")
	var recent: Array = EditorInterface.get_editor_settings().get_project_metadata("asset_manager", "recent_libraries", [])
	for index in recent.size():
		popup.add_item(str(recent[index]), 1000 + index)


func _bookmark_action(id: int) -> void:
	var settings := EditorInterface.get_editor_settings()
	var favorites: Array = settings.get_project_metadata("asset_manager", "favorites", [])
	if id == 0:
		var current := _bookmark_current()
		if current in favorites:
			favorites.erase(current)
		else:
			favorites.append(current)
		settings.set_project_metadata("asset_manager", "favorites", favorites)
		return
	if id >= 1000:
		var recent: Array = settings.get_project_metadata("asset_manager", "recent_libraries", [])
		if id - 1000 < recent.size():
			_set_library(str(recent[id - 1000]))
		return
	if id - 1 >= favorites.size():
		return
	var favorite: Dictionary = favorites[id - 1]
	var root := str(favorite.get("library", ""))
	var path := str(favorite.get("path", ""))
	if not DirAccess.dir_exists_absolute(root):
		_set_status("Favorite library is unavailable: " + root, true)
		return
	var target_category := str(favorite.get("category", "All"))
	if target_category not in CATEGORIES and target_category != "Tags":
		target_category = "All"
	search.text = ""
	_change_category(target_category, str(favorite.get("extension", "")), str(favorite.get("tag", "")))
	_set_library(root)
	var viewed := str(favorite.get("viewed", ""))
	if not viewed.is_empty():
		for index in list.item_count:
			if list.get_item_metadata(index) == viewed:
				list.select(index, true)
				_select(index)
				_view_folder_files()
				break
	var target := folder_list if not viewed.is_empty() and folder_list.visible else list
	for index in target.item_count:
		if target.get_item_metadata(index) == path:
			_activate_list(target)
			target.select(index, true)
			_select(index)
			target.ensure_current_is_visible()
			return
	if not path.is_empty():
		_set_status("Favorite file or folder is unavailable: " + path, true)


func _scan() -> void:
	_update_library_path_option()
	index_epoch += 1
	native_type_cache.clear()
	var open_folder := viewed_folder if folder_list.visible else ""
	files.clear()
	scan_errors.clear()
	selected = ""
	list.deselect_all()
	_clear_preview()
	if library_dir.is_empty():
		_set_status("Use the green book button or right-click to choose a library.")
	elif not DirAccess.dir_exists_absolute(library_dir):
		_set_status("Library not found: " + library_dir, true)
	else:
		if category == "Folders":
			_scan_root_folders()
		else:
			_scan_directory(library_dir)
		files.sort()
		var scale_files: Array[String] = files
		if category == "Folders":
			scale_files = []
			_collect_directory(library_dir, scale_files, scan_errors)
		_register_library_glbs(scale_files)
		if scan_errors.is_empty():
			_set_status("%d %s in library" % [files.size(), "folders" if category == "Folders" else "files"])
		else:
			_set_status("Cannot read directories: " + ", ".join(scan_errors), true)
		if not glb_scales_error.is_empty():
			_set_status(glb_scales_error, true)
		if not blacklist_error.is_empty():
			_set_status(blacklist_error, true)
		elif not tags_error.is_empty():
			_set_status(tags_error, true)
	_populate()
	if not open_folder.is_empty():
		for index in list.item_count:
			if list.get_item_metadata(index) == open_folder:
				list.select(index, true)
				active_list = list
				_select(index)
				viewed_folder = open_folder
				_load_folder_files()
				folder_list.grab_focus()
				return
		_close_folder_files()
		_set_status("The viewed folder is no longer available.", true)
	if not blacklist_error.is_empty():
		_set_status(blacklist_error, true)


func _scan_root_folders() -> void:
	_collect_child_folders(library_dir, files, scan_errors)


func _collect_child_folders(path: String, results: Array[String], errors: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		errors.append(path)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if not name.begins_with(".") and dir.current_is_dir() and not dir.is_link(name):
			results.append(path.path_join(name))
		name = dir.get_next()
	dir.list_dir_end()


func _scan_directory(path: String) -> void:
	_collect_directory(path, files, scan_errors)


func _background_index(root: String, current_category: String, folder: String, epoch: int) -> Dictionary:
	var found: Array[String] = []
	var lower: Array[String] = []
	var scale_files: Array[String] = []
	var errors: Array[String] = []
	if current_category == "Folders":
		_collect_child_folders(root, found, errors)
		_collect_directory(root, scale_files, errors)
		if not folder.is_empty():
			_collect_directory(folder, lower, errors)
	else:
		_collect_directory(root, found, errors)
		scale_files = found
	found.sort()
	lower.sort()
	var stamps: Dictionary = {}
	for path in found:
		stamps[path] = FileAccess.get_modified_time(path)
	for path in lower:
		stamps[path] = FileAccess.get_modified_time(path)
	return {"root": root, "category": current_category, "folder": folder, "epoch": epoch, "files": found, "lower": lower, "scale_files": scale_files, "errors": errors, "stamps": stamps}


func _update_background_index(delta: float) -> void:
	if index_thread != null and not index_thread.is_alive():
		var result: Dictionary = index_thread.wait_to_finish()
		index_thread = null
		index_timer = 0.0
		if result["epoch"] == index_epoch and result["root"] == library_dir and result["category"] == category and result["folder"] == viewed_folder:
			_register_library_glbs(result["scale_files"])
			var archive_changed: bool = _zip_view_open() and index_stamps.has(viewed_folder) and index_stamps[viewed_folder] != result["stamps"].get(viewed_folder)
			var changes: bool = result["files"] != files
			var modified: bool = result["stamps"] != index_stamps
			index_stamps = result["stamps"]
			if changes:
				files.assign(result["files"])
				_populate()
			elif modified:
				native_type_cache.clear()
				_populate()
			if category == "Folders" and folder_list.visible:
				if viewed_folder not in files:
					_close_folder_files()
					_set_status("The viewed folder is no longer available.", true)
				elif result["lower"] != folder_files or modified:
					folder_files.assign(result["lower"])
					_populate_folder_files()
			elif archive_changed:
				var previous: Array[String] = []
				for index in folder_list.get_selected_items():
					previous.append(str(folder_list.get_item_metadata(index)))
				var previous_selected := selected
				_load_folder_files()
				for index in folder_list.item_count:
					if folder_list.get_item_metadata(index) in previous:
						folder_list.select(index, false)
						if active_list == folder_list and folder_list.get_item_metadata(index) == previous_selected:
							_select(index)
			if not result["errors"].is_empty() and result["errors"] != scan_errors:
				scan_errors.assign(result["errors"])
				_set_status("Cannot read directories: " + ", ".join(scan_errors), true)
			elif result["errors"].is_empty():
				scan_errors.clear()
	index_timer += delta
	if index_thread == null and index_timer >= 5.0 and is_visible_in_tree() and not library_dir.is_empty():
		index_timer = 0.0
		if not DirAccess.dir_exists_absolute(library_dir):
			_set_status("Library not found: " + library_dir, true)
			return
		index_thread = Thread.new()
		var error := index_thread.start(_background_index.bind(library_dir, category, viewed_folder, index_epoch))
		if error != OK:
			index_thread = null
			_set_status("Could not start background library scan: " + error_string(error), true)


func _collect_directory(path: String, results: Array[String], errors: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		errors.append(path)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if not name.begins_with(".") and not dir.is_link(name):
			var full := path.path_join(name)
			if dir.current_is_dir():
				_collect_directory(full, results, errors)
			elif not name.ends_with(".import") and not name.ends_with(".uid"):
				results.append(full)
		name = dir.get_next()
	dir.list_dir_end()


func _category_for(path: String) -> String:
	var ext := path.get_extension().to_lower()
	if ext in IMAGES:
		return "Images"
	if ext in MODELS:
		return "3D"
	if ext in FONTS:
		return "Font"
	if ext in AUDIO:
		return "Sound"
	if ext in VIDEOS:
		return "Video"
	if ext in SCENES:
		return "Scenes"
	if ext in SCRIPTS:
		return "Scripts"
	if ext in SHADERS:
		return "Shaders"
	if ext in RESOURCES:
		return "Resources"
	if ext in ARCHIVES:
		return "ZIP"
	return "Other"


func _native_type_info(path: String) -> Dictionary:
	var ext := path.get_extension().to_lower()
	if ext not in ["tres", "res", "tscn", "scn", "material", "anim", "mesh"]:
		return {}
	var zip_entry := _zip_view_open() and not path.is_absolute_path()
	var source := viewed_folder if zip_entry else path
	var key := source + "|" + path if zip_entry else path
	var stamp := FileAccess.get_modified_time(source)
	if native_type_cache.has(key) and native_type_cache[key]["stamp"] == stamp:
		return native_type_cache[key]
	var bytes := PackedByteArray()
	var file: FileAccess
	var signature := ""
	if zip_entry:
		var result := _read_zip_entry(path)
		if result.has("error"):
			_set_status(str(result["error"]), true)
			return {}
		bytes = result["data"]
		signature = bytes.slice(0, 4).get_string_from_ascii()
	else:
		file = FileAccess.open(path, FileAccess.READ)
		if file == null:
			_set_status("Cannot read Godot asset: %s (%s)." % [path, error_string(FileAccess.get_open_error())], true)
			return {}
		signature = file.get_buffer(4).get_string_from_ascii()
		file.seek(0)
		if signature in ["RSRC", "RSCC"]:
			bytes = file.get_buffer(mini(file.get_length(), 1052))
	var types: Array[String] = []
	var dependencies := false
	var binary := signature in ["RSRC", "RSCC"]
	if binary:
		dependencies = true
		if bytes.slice(0, 4).get_string_from_ascii() == "RSRC" and bytes.size() >= 28:
			var big_endian := bytes.decode_u32(4) != 0
			var length := bytes.decode_u32(24)
			if big_endian:
				length = (int(bytes[24]) << 24) | (int(bytes[25]) << 16) | (int(bytes[26]) << 8) | int(bytes[27])
			if length > 0 and length <= 1024 and length <= bytes.size() - 28:
				var type_length := length - 1 if bytes[28 + length - 1] == 0 else length
				var type := bytes.slice(28, 28 + type_length).get_string_from_utf8()
				if not type.is_empty():
					types.append(type)
		var info := {"stamp": stamp, "types": types, "dependencies": dependencies, "binary": true}
		native_type_cache[key] = info
		return info
	if ext in ["res", "scn"]:
		return {}
	var regex := RegEx.new()
	regex.compile('(?:^|\\s)type\\s*=\\s*"([^"]+)"')
	if zip_entry:
		for line in bytes.get_string_from_utf8().split("\n"):
			if _native_type_line(line, regex, types):
				dependencies = true
	else:
		while file.get_position() < file.get_length():
			if _native_type_line(file.get_line(), regex, types):
				dependencies = true
	var info := {"stamp": stamp, "types": types, "dependencies": dependencies}
	native_type_cache[key] = info
	return info


func _native_type_line(line: String, regex: RegEx, types: Array[String]) -> bool:
	line = line.strip_edges()
	if line.begins_with("[gd_resource ") or line.begins_with("[node "):
		var found := regex.search(line)
		if found != null and found.get_string(1) not in types:
			types.append(found.get_string(1))
	return line.begins_with("[ext_resource ")


func _native_categories(path: String) -> Array[String]:
	var info := _native_type_info(path)
	if info.has("categories"):
		return info["categories"]
	var result: Array[String] = []
	for type in info.get("types", []):
		if not ClassDB.class_exists(type):
			continue
		var pairs := {
			"Materials": ["Material"],
			"2D": ["Node2D", "Control"],
			"3D": ["Mesh", "Node3D"],
			"Images": ["Texture2D"],
			"Sound": ["AudioStream"],
			"Font": ["Font"],
			"Animations": ["Animation", "AnimationLibrary", "AnimationNode", "AnimationMixer", "SpriteFrames"],
			"Tiles": ["TileSet", "TileMapLayer", "TileMap"],
			"Physics": ["PhysicsMaterial", "Shape2D", "Shape3D", "PhysicsBody2D", "PhysicsBody3D"],
			"Navigation": ["NavigationMesh", "NavigationPolygon", "NavigationRegion2D", "NavigationRegion3D"],
			"Environment": ["Environment", "Sky"],
			"Shaders": ["Shader"],
		}
		for kind in pairs:
			for base in pairs[kind]:
				if ClassDB.class_exists(base) and (type == base or ClassDB.is_parent_class(type, base)):
					if kind not in result:
						result.append(kind)
					break
		if type.begins_with("GPUParticles") or type.begins_with("CPUParticles") or type == "ParticleProcessMaterial":
			if "Particles" not in result:
				result.append("Particles")
		if type.ends_with("SkyMaterial") and "Environment" not in result:
			result.append("Environment")
	if not info.is_empty():
		info["categories"] = result
	return result


func _matches_category(path: String, kind: String) -> bool:
	return _category_for(path) == kind or kind in _native_categories(path)


func _category_label(name: String) -> String:
	match name:
		"Sound": return "Audio"
		"Font": return "Fonts"
		"ZIP": return "Archives"
		_: return name


func _category_icon(name: String) -> Texture2D:
	var icon := "File"
	match name:
		"Folders": icon = "Folder"
		"Images": icon = "Image"
		"3D": icon = "MeshInstance3D"
		"2D": icon = "Polygon2D"
		"Sound": icon = "AudioStreamPlayer"
		"Video": icon = "VideoStreamPlayer"
		"Font": icon = "FontFile"
		"Scenes": icon = "PackedScene"
		"Scripts": icon = "Script"
		"Shaders": icon = "Shader"
		"Resources": icon = "Resource"
		"Materials": icon = "StandardMaterial3D"
		"Particles": icon = "GPUParticles2D"
		"Animations": icon = "Animation"
		"Tiles": icon = "TileSet"
		"Physics": icon = "PhysicsMaterial"
		"Navigation": icon = "NavigationRegion2D"
		"Environment": icon = "Environment"
		"ZIP": icon = "PackedDataContainer"
	var theme := EditorInterface.get_editor_theme()
	return theme.get_icon(icon if theme.has_icon(icon, "EditorIcons") else "File", "EditorIcons")


func _refresh_category_tree() -> void:
	if category_tree == null:
		return
	var collapsed: Dictionary = {}
	for name in category_items:
		var item: TreeItem = category_items[name]
		collapsed[name] = item.collapsed
	if category != "Folders":
		category_extensions.clear()
		for path in files:
			if category != "Blacklisted" and not show_blacklisted_button.button_pressed and _is_blacklisted(path, false):
				continue
			var ext := path.get_extension().to_lower()
			if ext.is_empty():
				continue
			var kinds: Array[String] = [_category_for(path)]
			for kind in _native_categories(path):
				if kind not in kinds:
					kinds.append(kind)
			for kind in kinds:
				if not category_extensions.has(kind):
					category_extensions[kind] = {}
				category_extensions[kind][ext] = true
	if not category_extension.is_empty():
		if not category_extensions.has(category):
			category_extensions[category] = {}
		category_extensions[category][category_extension] = true
	category_tree.set_block_signals(true)
	category_tree.clear()
	category_items.clear()
	var root := category_tree.create_item()
	var selected_item: TreeItem
	var tags_item := category_tree.create_item(root)
	tags_item.set_text(0, "Tags")
	tags_item.set_icon(0, _category_icon("Other"))
	tags_item.set_metadata(0, {"category": "Tags", "extension": "", "tag": ""})
	category_items["Tags"] = tags_item
	if category == "Tags" and selected_tag.is_empty():
		selected_item = tags_item
	var names: Array = _library_tags().keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	for name in names:
		var child := category_tree.create_item(tags_item)
		child.set_text(0, name)
		child.set_icon(0, _category_icon("Other"))
		child.set_metadata(0, {"category": "Tags", "extension": "", "tag": name})
		if category == "Tags" and selected_tag == name:
			selected_item = child
	tags_item.collapsed = bool(collapsed.get("Tags", false))
	for name in CATEGORIES:
		if name == "Tags":
			continue
		var item := category_tree.create_item(root)
		item.set_text(0, _category_label(name))
		item.set_icon(0, _category_icon(name))
		item.set_metadata(0, {"category": name, "extension": ""})
		category_items[name] = item
		if name == category:
			selected_item = item
		var extensions: Array = category_extensions.get(name, {}).keys()
		extensions.sort()
		for ext in extensions:
			var child := category_tree.create_item(item)
			child.set_text(0, "." + str(ext))
			child.set_icon(0, _category_icon(name))
			child.set_metadata(0, {"category": name, "extension": ext})
			if name == category and ext == category_extension:
				selected_item = child
		item.collapsed = bool(collapsed.get(name, true))
	if selected_item != null:
		selected_item.select(0)
	category_tree.set_block_signals(false)


func _category_tree_selected() -> void:
	var item := category_tree.get_selected()
	if item == null:
		return
	var selection: Dictionary = item.get_metadata(0)
	var name := str(selection["category"])
	var extension := str(selection["extension"])
	var tag := str(selection.get("tag", ""))
	if name != category or extension != category_extension or tag != selected_tag:
		_apply_tree_selection.call_deferred(name, extension, tag)


func _apply_tree_selection(name: String, extension: String, tag: String = "") -> void:
	var item := category_tree.get_selected()
	if item == null:
		return
	var selection: Dictionary = item.get_metadata(0)
	if selection["category"] == name and selection["extension"] == extension and str(selection.get("tag", "")) == tag:
		_change_category(name, extension, tag)


func _fuzzy_match(needle: String, haystack: String) -> bool:
	needle = needle.to_lower()
	haystack = haystack.to_lower()
	var position := 0
	for character in needle:
		position = haystack.find(character, position)
		if position < 0:
			return false
		position += 1
	return true


func _sorted_paths(paths: Array[String], zip_entries: bool = false) -> Array[String]:
	var result := paths.duplicate()
	var mode := sort_option.selected
	if mode == 0:
		result.sort()
		return result
	var modified: Dictionary = {}
	if mode == 3 and not zip_entries:
		for path in result:
			modified[path] = FileAccess.get_modified_time(path)
	result.sort_custom(func(a: String, b: String) -> bool:
		if mode == 3 and not zip_entries and modified[a] != modified[b]:
			return modified[a] > modified[b]
		if mode == 2 and a.get_extension().to_lower() != b.get_extension().to_lower():
			return a.get_extension().to_lower() < b.get_extension().to_lower()
		var left := a.get_file().to_lower()
		var right := b.get_file().to_lower()
		return a < b if left == right else left.naturalnocasecmp_to(right) < 0
	)
	return result


func _set_grid_view(enabled: bool) -> void:
	thumbnail_queue.clear()
	for target in [list, folder_list]:
		target.icon_mode = ItemList.ICON_MODE_TOP if enabled else ItemList.ICON_MODE_LEFT
		target.max_columns = 0 if enabled else 1
		target.fixed_column_width = int(110 * EditorInterface.get_editor_scale()) if enabled else 0
		target.fixed_icon_size = Vector2i(72, 72) * EditorInterface.get_editor_scale() if enabled else Vector2i.ZERO
	_populate()
	if folder_list.visible:
		_populate_folder_files()


func _grid_icon_kind(path: String, target: ItemList) -> String:
	if category == "Folders" and target == list:
		return "Folders"
	var kind := _category_for(path)
	var context := folder_category if target == folder_list else category
	if context not in ["All", "Folders", "ZIP"] and _matches_category(path, context):
		return context
	if kind in ["Resources", "Scenes"]:
		var native := _native_categories(path)
		if not native.is_empty():
			return native[0]
	return kind


func _grid_icon(kind: String, pixel_size: int) -> Texture2D:
	var key := "%s|%d" % [kind, pixel_size]
	if not grid_icon_cache.has(key):
		grid_icon_cache[key] = GridIcons.create(kind, pixel_size)
	return grid_icon_cache[key]


func _queue_thumbnails(target: ItemList, zip_entries: bool) -> void:
	if not grid_button.button_pressed:
		return
	for index in range(thumbnail_queue.size() - 1, -1, -1):
		if thumbnail_queue[index]["list"] == target:
			thumbnail_queue.remove_at(index)
	var pixel_size := maxi(1, roundi(72.0 * EditorInterface.get_editor_scale()))
	for index in target.item_count:
		var path: String = target.get_item_metadata(index)
		target.set_item_icon(index, _grid_icon(_grid_icon_kind(path, target), pixel_size))
		if category == "Folders" and target == list:
			continue
		if path.get_extension().to_lower() not in IMAGES + ["gltf", "glb"]:
			continue
		var archive := viewed_folder if zip_entries else ""
		var stamp := FileAccess.get_modified_time(archive if zip_entries else path)
		var key := "%s|%s|%d|%d" % [archive, path, stamp, pixel_size]
		if thumbnail_cache.has(key):
			target.set_item_icon(index, thumbnail_cache[key])
		else:
			thumbnail_queue.append({"list": target, "index": index, "path": path, "archive": archive, "key": key})


func _process_thumbnail() -> void:
	if not grid_button.button_pressed or thumbnail_queue.is_empty() or thumbnail_busy:
		return
	var request: Dictionary = thumbnail_queue.pop_front()
	var target: ItemList = request["list"]
	var index: int = request["index"]
	var path: String = request["path"]
	var archive: String = request["archive"]
	if not is_instance_valid(target) or index >= target.item_count or target.get_item_metadata(index) != path or (not archive.is_empty() and archive != viewed_folder):
		return
	if path.get_extension().to_lower() in ["gltf", "glb"]:
		if DisplayServer.get_name() != "headless":
			_render_model_thumbnail(request)
		return
	var bytes := PackedByteArray()
	if archive.is_empty():
		bytes = FileAccess.get_file_as_bytes(path)
	else:
		var result := _read_zip_entry(path)
		if result.has("error"):
			_thumbnail_unavailable(request, str(result["error"]))
			return
		bytes = result["data"]
	var image := _image_from_zip(bytes, path.get_extension().to_lower())
	if image == null or image.is_empty():
		_thumbnail_unavailable(request, "Image thumbnail could not be decoded.")
		return
	var pixel_size := maxi(1, roundi(72.0 * EditorInterface.get_editor_scale()))
	if path.get_extension().to_lower() == "svg" and max(image.get_width(), image.get_height()) < pixel_size:
		var svg_error := image.load_svg_from_buffer(bytes, float(pixel_size) / maxf(image.get_width(), image.get_height()))
		if svg_error != OK:
			_thumbnail_unavailable(request, "SVG thumbnail could not be rendered: " + error_string(svg_error))
			return
	var factor := minf(1.0, float(pixel_size) / maxf(image.get_width(), image.get_height()))
	image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var texture := ImageTexture.create_from_image(image)
	_store_thumbnail(request, texture)


func _thumbnail_unavailable(request: Dictionary, message: String) -> void:
	var target: ItemList = request["list"]
	var index: int = request["index"]
	if is_instance_valid(target) and index < target.item_count and target.get_item_metadata(index) == request["path"]:
		target.set_item_tooltip(index, target.get_item_tooltip(index) + "\n" + message)


func _store_thumbnail(request: Dictionary, texture: Texture2D) -> void:
	if thumbnail_cache.size() >= 256:
		thumbnail_cache.erase(thumbnail_cache.keys()[0])
	thumbnail_cache[request["key"]] = texture
	var target: ItemList = request["list"]
	var index: int = request["index"]
	if is_instance_valid(target) and grid_button.button_pressed and index < target.item_count and target.get_item_metadata(index) == request["path"] and (str(request["archive"]).is_empty() or request["archive"] == viewed_folder):
		target.set_item_icon(index, texture)


func _render_model_thumbnail(request: Dictionary) -> void:
	thumbnail_busy = true
	var path: String = request["path"]
	var archive: String = request["archive"]
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.set_handle_binary_image(GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED)
	var error := ERR_INVALID_DATA
	if archive.is_empty():
		error = document.append_from_file(path, state)
	elif archive == viewed_folder:
		var data := _read_zip_entry(path)
		if not data.has("error"):
			var prepared := _prepare_zip_gltf(data["data"], path.get_extension().to_lower(), path)
			if not prepared.has("error"):
				error = document.append_from_buffer(prepared["data"], "", state)
	if error != OK:
		_thumbnail_unavailable(request, "Model thumbnail could not be loaded: " + error_string(error))
		thumbnail_busy = false
		return
	var scene := document.generate_scene(state)
	if scene == null:
		_thumbnail_unavailable(request, "Model thumbnail scene could not be created.")
		thumbnail_busy = false
		return
	_add_importer_meshes(scene, {})
	var viewport := SubViewport.new()
	viewport.size = Vector2i.ONE * maxi(1, roundi(96.0 * EditorInterface.get_editor_scale()))
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	viewport.add_child(scene)
	var bounds := _character_model_bounds(scene)
	if bounds.is_empty():
		_thumbnail_unavailable(request, "Model has no visible geometry for a thumbnail.")
		viewport.queue_free()
		thumbnail_busy = false
		return
	var combined := bounds[0]
	for index in range(1, bounds.size()):
		combined = combined.merge(bounds[index])
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.12, 0.12, 0.12)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.8
	viewport.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	viewport.add_child(light)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	var radius := maxf(combined.size.length() * 0.5, 0.001)
	camera.near = maxf(radius * 0.001, 0.00001)
	camera.far = maxf(radius * 20.0, 10.0)
	camera.position = combined.get_center() + Vector3(1, 0.8, 1).normalized() * radius * 3.2
	camera.look_at(combined.get_center(), Vector3.UP)
	camera.current = true
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	thumbnail_busy = false
	if image != null and not image.is_empty():
		_store_thumbnail(request, ImageTexture.create_from_image(image))
	else:
		_thumbnail_unavailable(request, "Model thumbnail could not be rendered.")


func _change_category(name: String, extension: String = "", tag: String = "") -> void:
	var old_category := category
	_close_folder_files()
	category = name
	category_extension = extension
	selected_tag = tag if name == "Tags" else ""
	list.drag_allowed = true
	selected = ""
	list.deselect_all()
	_clear_preview()
	if old_category == "Folders" or category == "Folders":
		_scan()
	else:
		_populate()


func _zip_view_open() -> bool:
	return folder_list != null and folder_list.visible and category in ["ZIP", "Blacklisted", "Tags"]


func _can_view_special_archive() -> bool:
	if category not in ["Blacklisted", "Tags"] or active_list != list:
		return false
	var indices := list.get_selected_items()
	return not indices.is_empty() and str(list.get_item_metadata(indices[0])).get_extension().to_lower() == "zip"


func _blacklist_display_paths() -> Array[String]:
	var result: Array[String] = []
	var library: Dictionary = blacklist.get(_glb_library_root(), {})
	var keys: Dictionary = library.get("files", {}).duplicate()
	for archive in library.get("archives", {}):
		if not library["archives"][archive].is_empty():
			keys[archive] = true
	for relative in keys:
		if _safe_library_file(_glb_library_root(), relative):
			result.append(library_dir.path_join(relative))
	return result


func _change_folder_category(name: String) -> void:
	folder_category = name
	folder_filter.select(FILE_CATEGORIES.find(name))
	range_anchor = -1
	if not folder_list.visible:
		return
	_activate_list(folder_list)
	_populate_folder_files()


func _search_changed(_text: String) -> void:
	if folder_list.visible:
		_populate_folder_files()
	else:
		_populate()


func _activate_library_item(index: int) -> void:
	if category not in ["Folders", "ZIP"] and not (category in ["Blacklisted", "Tags"] and str(list.get_item_metadata(index)).get_extension().to_lower() == "zip"):
		return
	_activate_list(list)
	if not list.is_selected(index):
		list.select(index, true)
	_select(index)
	_view_folder_files()


func _view_folder_files() -> void:
	if (_active_category() not in ["Folders", "ZIP"] and not _can_view_special_archive()) or active_list.get_selected_items().is_empty():
		_set_status("Select a folder or ZIP archive first.", true)
		return
	var folder := selected if not selected.is_empty() else str(active_list.get_item_metadata(active_list.get_selected_items()[0]))
	if category == "Folders" and not DirAccess.dir_exists_absolute(folder):
		_set_status("Cannot access folder: " + folder, true)
		return
	if category in ["ZIP", "Blacklisted", "Tags"] and folder.get_extension().to_lower() != "zip":
		_set_status("Browsing %s archives is not supported; only ZIP archives can be opened." % folder.get_extension().to_upper(), true)
		return
	viewed_folder = folder
	list.size_flags_stretch_ratio = 0.3
	list.custom_minimum_size.y = 42 * EditorInterface.get_editor_scale()
	folder_panel.show()
	folder_list.show()
	folder_list.drag_allowed = category not in ["ZIP", "Blacklisted", "Tags"]
	_load_folder_files()
	folder_list.grab_focus()


func _load_folder_files() -> void:
	folder_files.clear()
	var errors: Array[String] = []
	if category == "Blacklisted":
		var library: Dictionary = blacklist.get(_glb_library_root(), {})
		var archives: Dictionary = library.get("archives", {})
		folder_files.assign(archives.get(_glb_relative_path(viewed_folder), {}).keys())
	elif category == "Tags":
		folder_files.assign(_tagged_archive_entries(_glb_relative_path(viewed_folder)).keys())
	elif category == "ZIP":
		var reader := ZIPReader.new()
		var error := reader.open(viewed_folder)
		if error != OK:
			errors.append("%s: %s" % [viewed_folder, error_string(error)])
		else:
			var entries := reader.get_files()
			var counts: Dictionary = {}
			for entry in entries:
				counts[entry] = counts.get(entry, 0) + 1
			for entry in entries:
				if entry.ends_with("/"):
					continue
				if not _safe_zip_entry(entry) or counts[entry] != 1:
					errors.append("Unsafe or duplicate ZIP entry: " + entry)
				else:
					folder_files.append(entry)
			reader.close()
	else:
		_collect_directory(viewed_folder, folder_files, errors)
	folder_files.sort()
	folder_list.deselect_all()
	if active_list == folder_list:
		selected = ""
		_clear_preview()
	_populate_folder_files()
	if errors.is_empty():
		_set_status("%d files in %s" % [folder_files.size(), viewed_folder])
	else:
		_set_status("Cannot list some entries: " + ", ".join(errors), true)


func _safe_zip_entry(entry: String) -> bool:
	if entry.is_empty() or entry.begins_with("/") or "\\" in entry or ":" in entry:
		return false
	for component in entry.split("/"):
		if component.is_empty() or component in [".", ".."]:
			return false
	return true


func _read_zip_entry(entry: String) -> Dictionary:
	if not _safe_zip_entry(entry):
		return {"error": "Unsafe ZIP entry: " + entry}
	var reader := ZIPReader.new()
	var error := reader.open(viewed_folder)
	if error != OK:
		return {"error": "Cannot open ZIP archive: " + error_string(error)}
	var count := 0
	for name in reader.get_files():
		if name == entry:
			count += 1
	if count != 1:
		reader.close()
		return {"error": "ZIP entry is missing or duplicated: " + entry}
	var data := reader.read_file(entry, true)
	reader.close()
	if data.is_empty():
		return {"error": "ZIP entry is empty or could not be read: " + entry}
	return {"data": data}


func _populate_folder_files() -> void:
	var previous: Array[String] = []
	for index in folder_list.get_selected_items():
		previous.append(folder_list.get_item_metadata(index))
	folder_list.clear()
	var zip_view := _zip_view_open()
	for path in _sorted_paths(folder_files, zip_view):
		if category != "Blacklisted" and not show_blacklisted_button.button_pressed and _is_blacklisted(path, zip_view):
			continue
		var relative := path if zip_view else path.trim_prefix(viewed_folder).trim_prefix("/").trim_prefix("\\")
		if (folder_category == "All" or _matches_category(path, folder_category)) and _fuzzy_match(search.text.strip_edges(), relative):
			folder_list.add_item(path.get_file())
			var index := folder_list.item_count - 1
			folder_list.set_item_metadata(index, path)
			folder_list.set_item_tooltip(index, relative)
			if _is_blacklisted(path, zip_view):
				folder_list.set_item_tooltip(index, relative + "\nBlacklisted")
				folder_list.set_item_custom_fg_color(index, Color(1.0, 0.62, 0.35))
			if path in previous:
				folder_list.select(index, false)
	if active_list == folder_list and not selected.is_empty() and selected not in previous:
		selected = ""
		_clear_preview()
	elif active_list == folder_list and not selected.is_empty():
		var found := false
		for index in folder_list.get_selected_items():
			if folder_list.get_item_metadata(index) == selected:
				found = true
				break
		if not found:
			var remaining := folder_list.get_selected_items()
			if remaining.is_empty():
				selected = ""
				_clear_preview()
			else:
				_select(remaining[0])
	_update_library_count()
	_queue_thumbnails(folder_list, zip_view)


func _close_folder_files() -> void:
	if folder_list == null:
		return
	var focus := get_viewport().gui_get_focus_owner()
	var had_focus := focus != null and folder_panel.is_ancestor_of(focus)
	folder_list.hide()
	folder_panel.hide()
	folder_list.clear()
	folder_files.clear()
	folder_list.drag_allowed = true
	viewed_folder = ""
	folder_category = "All"
	folder_filter.select(0)
	list.size_flags_stretch_ratio = 1.0
	list.custom_minimum_size.y = 0.0
	active_list = list
	if had_focus:
		list.grab_focus()


func _activate_list(target: ItemList) -> void:
	if active_list == target:
		return
	active_list = target
	range_anchor = -1
	var indices := target.get_selected_items()
	if indices.is_empty():
		selected = ""
		_clear_preview()
	else:
		_select(indices[0])
	_update_library_count()


func _list_focus_entered(target: ItemList) -> void:
	_activate_list(target)
	_prune_missing_blacklist_entries()


func _on_list_selection(target: ItemList, index: int, is_selected: bool) -> void:
	_activate_list(target)
	_multi_select(index, is_selected)


func _populate() -> void:
	range_anchor = -1
	var previous: Array[String] = []
	for index in list.get_selected_items():
		previous.append(list.get_item_metadata(index))
	list.clear()
	var active_index := -1
	var display_files := _blacklist_display_paths() if category == "Blacklisted" else (_tag_display_paths() if category == "Tags" else files)
	for path in _sorted_paths(display_files):
		if category not in ["Folders", "Blacklisted"] and not show_blacklisted_button.button_pressed and _is_blacklisted(path, false):
			continue
		var relative := path.trim_prefix(library_dir).trim_prefix("/").trim_prefix("\\")
		var matches_search := category in ["Folders", "ZIP", "Blacklisted", "Tags"] and folder_list.visible or _fuzzy_match(search.text.strip_edges(), relative)
		if (category in ["All", "Folders", "Blacklisted", "Tags"] or _matches_category(path, category)) and (category_extension.is_empty() or path.get_extension().to_lower() == category_extension) and matches_search:
			var icon: Texture2D
			if category == "Folders":
				icon = EditorInterface.get_editor_theme().get_icon("Folder", "EditorIcons")
			list.add_item(path.get_file(), icon)
			var index := list.item_count - 1
			list.set_item_metadata(index, path)
			list.set_item_tooltip(index, relative)
			if category != "Folders" and _is_blacklisted(path, false):
				list.set_item_tooltip(index, relative + "\nBlacklisted")
				list.set_item_custom_fg_color(index, Color(1.0, 0.62, 0.35))
			elif category == "Blacklisted":
				list.set_item_tooltip(index, relative + "\nContains blacklisted ZIP entries")
			if path in previous:
				list.select(index, false)
				if path == selected:
					active_index = index
	if active_list == list and not selected.is_empty() and active_index < 0:
		var remaining := list.get_selected_items()
		if remaining.is_empty():
			selected = ""
			_clear_preview()
		else:
			_select(remaining[0])
	_update_library_count()
	_queue_thumbnails(list, false)
	_refresh_category_tree()


func _multi_select(index: int, is_selected: bool) -> void:
	if is_selected:
		_select(index)
	elif active_list.get_item_metadata(index) == selected:
		var remaining := active_list.get_selected_items()
		if remaining.is_empty():
			selected = ""
			_clear_preview()
			if category in ["Folders", "ZIP", "Blacklisted", "Tags"] and active_list == list and folder_list.visible:
				_close_folder_files()
				_set_status("Select a folder or ZIP archive to view its files.")
		else:
			_select(remaining[0])
	_update_library_count()


func _select_all() -> void:
	range_anchor = -1
	for index in active_list.item_count:
		active_list.select(index, false)
	if selected.is_empty() and active_list.item_count > 0:
		_select(0)
	_update_library_count()


func _update_library_count() -> void:
	if folder_list.visible:
		library_count.text = "%d %s | %d files shown | %d selected" % [list.item_count, "folders" if category == "Folders" else ("archives" if category == "ZIP" else "items"), folder_list.item_count, active_list.get_selected_items().size()]
	else:
		library_count.text = "%d shown | %d selected" % [list.item_count, list.get_selected_items().size()]
	_update_info()


func _update_info_toggle() -> void:
	var icon := "GuiVisibilityVisible" if info_toggle.button_pressed else "GuiVisibilityHidden"
	info_toggle.icon = EditorInterface.get_editor_theme().get_icon(icon, "EditorIcons")
	info_toggle.tooltip_text = ("Hide" if info_toggle.button_pressed else "Show") + " information (Ctrl+Alt+V)"


func _set_info_visible(visible: bool) -> void:
	info.visible = visible
	_update_info_toggle()


func _update_info() -> void:
	if info == null or list == null:
		return
	var indices := active_list.get_selected_items()
	var active_category := _active_category()
	var folders_active := active_category in ["Folders", "ZIP"]
	var lines := PackedStringArray(["Selected %s: %d" % ["archives" if active_category == "ZIP" else ("folders" if folders_active else "files"), indices.size()]])
	for index in indices:
		lines.append("  " + active_list.get_item_text(index))
	if folder_list.visible:
		lines.append(("Viewing ZIP: " if _zip_view_open() else "Viewing folder: ") + viewed_folder)
	if not preview_info.is_empty():
		lines.append("\nCurrent item:\n" + preview_info)
	if is_instance_valid(preview_model):
		lines.append("Preview bounds: %s x %s x %s m" % [String.num(model_bounds_size.x, 6), String.num(model_bounds_size.y, 6), String.num(model_bounds_size.z, 6)])
	var destination := _category_destination(active_category)
	lines.append("\n%s folder: %s" % [_category_label(active_category), destination if not destination.is_empty() else "Not set"])
	lines.append("Library: " + (library_dir if not library_dir.is_empty() else "Not selected"))
	if not status_message.is_empty():
		lines.append("Status: " + status_message)
	lines.append("Right-click for actions")
	info.text = "\n".join(lines)


func _clear_preview() -> void:
	preview_serial += 1
	if shader_sample_dialog != null:
		shader_sample_dialog.hide()
	shader_sample_polygon = null
	if shader_inspector != null:
		shader_inspector.edit(null)
	if shader_fallback_editors != null:
		for editor in shader_fallback_editors.get_children():
			shader_fallback_editors.remove_child(editor)
			editor.queue_free()
	shader_overlay.hide()
	shader_panel.hide()
	shader_material = null
	shader_original = null
	shader_preview_depth_fix = false
	shader_parameters = null
	player.stop()
	player.stream_paused = false
	player.stream = null
	audio_paused_position = 0.0
	audio_paused_seek = false
	waveform.set_stream(null)
	waveform.hide()
	audio_controls.hide()
	picture.texture = null
	picture.hide()
	font_sample.hide()
	font_text.hide()
	scene2d_container.hide()
	if scene2d_root:
		scene2d_root.free()
		scene2d_root = null
	scene2d_camera = null
	model_container.hide()
	model_axes.hide()
	model_axes.modulate.a = 1.0
	model_axes.model_orientation = null
	model_axes.camera = null
	model_save_button.hide()
	model_controls.hide()
	model_animations.clear()
	model_animation_players.clear()
	animation_index = -1
	model_pivot = null
	model_orientation = null
	model_scale_node = null
	model_camera = null
	model_environment = null
	model_debug = null
	model_grid = null
	preview_model = null
	model_frozen = false
	model_dragging = false
	model_panning = false
	model_drag_distance = 0.0
	frozen_animation_players.clear()
	model_zoom = 1.0
	model_pan = Vector2.ZERO
	model_scale = Vector3.ONE
	model_mesh_statistics.clear()
	model_container.tooltip_text = "Left-drag to rotate, middle-drag to pan, scroll to zoom, click or right-click to freeze"
	if model_root:
		model_root.free()
		model_root = null
	preview_message.text = "Select a file in Library"
	preview_message.show()
	preview_info = ""
	_update_info()


func _select(index: int) -> void:
	selected = active_list.get_item_metadata(index)
	_clear_preview()
	_update_library_count()
	preview_info = "Name: %s\nPath: %s" % [selected.get_file(), selected]
	if category in ["Blacklisted", "Tags"] and active_list == list and folder_list.visible and viewed_folder != selected:
		_close_folder_files()
	if _active_category() == "Folders":
		preview_info += "\nType: Folder"
		preview_message.text = "Library folder\n" + selected.get_file()
		if not DirAccess.dir_exists_absolute(selected):
			_set_status("Cannot access folder: " + selected, true)
		elif active_list == list and folder_list.visible and viewed_folder != selected:
			viewed_folder = selected
			_load_folder_files()
		_update_info()
		return
	if _active_category() == "ZIP":
		preview_info += "\nType: %s archive" % selected.get_extension().to_upper()
		preview_message.text = "%s archive\n%s" % [selected.get_extension().to_upper(), selected.get_file()]
		if folder_list.visible and viewed_folder != selected:
			if selected.get_extension().to_lower() == "zip":
				viewed_folder = selected
				_load_folder_files()
			else:
				_close_folder_files()
				_set_status("Only ZIP archives can be opened; this archive can still be copied or renamed.", true)
		_update_info()
		return
	var zip_entry := _zip_view_open() and active_list == folder_list
	var data := PackedByteArray()
	var size := 0
	if zip_entry:
		var result := _read_zip_entry(selected)
		if result.has("error"):
			_set_status(result["error"], true)
			return
		data = result["data"]
		size = data.size()
		preview_info += "\nArchive: " + viewed_folder
	else:
		var file := FileAccess.open(selected, FileAccess.READ)
		if file == null:
			_set_status("Cannot read file: " + selected, true)
			return
		size = file.get_length()
		file.close()
	var ext := selected.get_extension().to_lower()
	preview_info += "\nType: %s%s\nSize: %s (%d bytes)" % [_category_label(_category_for(selected)), " (." + ext + ")" if not ext.is_empty() else "", String.humanize_size(size), size]
	var modified := 0 if zip_entry else FileAccess.get_modified_time(selected)
	if modified > 0:
		preview_info += "\nModified (UTC): " + Time.get_datetime_string_from_unix_time(modified, true)
	var resource: Resource
	var native_info := _native_type_info(selected)
	if not native_info.get("types", []).is_empty():
		preview_info += "\nDeclared types: " + ", ".join(native_info["types"])
	if not zip_entry and ext not in SHADERS:
		var local := ProjectSettings.localize_path(selected)
		if local.begins_with("res://") and ResourceLoader.exists(local):
			resource = ResourceLoader.load(local)
		elif not local.begins_with("res://") and not native_info.is_empty() and not native_info["types"].is_empty() and ResourceLoader.exists(selected):
			var can_load: bool = not native_info["dependencies"]
			if native_info.get("binary", false):
				can_load = ResourceLoader.get_dependencies(selected).is_empty()
			if can_load:
				resource = ResourceLoader.load(selected)
	if ext in IMAGES or resource is Texture2D:
		var image: Image
		if zip_entry:
			image = _image_from_zip(data, ext)
		elif ext in IMAGES:
			image = Image.load_from_file(selected)
		if image != null and not image.is_empty():
			_show_texture(ImageTexture.create_from_image(image))
			preview_info += "\nDimensions: %d x %d" % [image.get_width(), image.get_height()]
		elif resource is Texture2D:
			_show_texture(resource)
			preview_info += "\nDimensions: %d x %d" % [resource.get_width(), resource.get_height()]
		else:
			preview_message.text = "Image could not be decoded. Import it into the project to preview."
	elif ext in AUDIO or resource is AudioStream:
		var stream := resource as AudioStream
		if stream == null:
			match ext:
				"wav": stream = AudioStreamWAV.load_from_buffer(data) if zip_entry else AudioStreamWAV.load_from_file(selected)
				"ogg": stream = AudioStreamOggVorbis.load_from_buffer(data) if zip_entry else AudioStreamOggVorbis.load_from_file(selected)
				"mp3": stream = AudioStreamMP3.load_from_buffer(data) if zip_entry else AudioStreamMP3.load_from_file(selected)
		if stream:
			player.stream = stream
			waveform.set_stream(stream)
			waveform.show()
			audio_controls.show()
			preview_message.hide()
			_update_audio_controls()
			preview_info += "\nAudio format: %s\nDuration: %.2f s" % [stream.get_class(), stream.get_length()]
			if stream is AudioStreamWAV:
				preview_info += "\nSample rate: %d Hz\nChannels: %s" % [stream.mix_rate, "Stereo" if stream.stereo else "Mono"]
			elif stream is AudioStreamOggVorbis and stream.packet_sequence and stream.packet_sequence.sampling_rate > 0:
				preview_info += "\nSample rate: %d Hz" % int(stream.packet_sequence.sampling_rate)
		else:
			preview_message.text = "Audio could not be decoded."
	elif ext in FONTS or resource is Font:
		var font := resource as Font
		if font == null:
			var font_file := FontFile.new()
			var error := ERR_UNAVAILABLE
			if zip_entry and ext not in ["fnt", "font"]:
				font_file.data = data
				error = OK if font_file.get_face_count() > 0 else ERR_FILE_CORRUPT
			elif not zip_entry:
				error = font_file.load_bitmap_font(selected) if ext in ["fnt", "font"] else font_file.load_dynamic_font(selected)
			if error == OK:
				font = font_file
		if font:
			font_sample.add_theme_font_override("font", font)
			font_sample.show()
			font_text.show()
			preview_message.hide()
			preview_info += "\nFont: %s\nStyle: %s\nFaces: %d" % [font.get_font_name(), font.get_font_style_name(), font.get_face_count()]
		else:
			preview_message.text = "Font could not be decoded."
	elif ext in ["gltf", "glb"]:
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		state.set_handle_binary_image(GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED)
		var error := ERR_INVALID_DATA
		if zip_entry:
			var prepared := _prepare_zip_gltf(data, ext, selected)
			if prepared.has("error"):
				preview_message.text = prepared["error"]
				_update_info()
				return
			error = document.append_from_buffer(prepared["data"], "", state)
		else:
			error = document.append_from_file(selected, state)
		if error == OK:
			var scene := document.generate_scene(state)
			if scene:
				_show_model(scene, true)
			else:
				preview_message.text = "Could not create the 3D scene."
		else:
			preview_message.text = "Could not load 3D model: " + error_string(error)
	elif ext in MODELS and resource is PackedScene:
		var scene: Node = resource.instantiate()
		if scene:
			_show_model(scene)
		else:
			preview_message.text = "Could not instantiate the imported 3D scene."
	elif resource is Mesh:
		var instance := MeshInstance3D.new()
		instance.mesh = resource
		_show_model(instance)
	elif resource is PackedScene and (_show_scene2d(resource) or _show_scene3d_particles(resource)):
		preview_info += "\nResource type: PackedScene"
	elif resource is ShaderMaterial or resource is Shader or ext in SHADERS:
		_show_shader_asset(resource, data, ext, zip_entry)
	elif resource is BaseMaterial3D:
		var instance := MeshInstance3D.new()
		instance.mesh = SphereMesh.new()
		instance.material_override = resource
		_show_model(instance)
		model_controls.hide()
		preview_info += "\nResource type: %s\nLive preview: sphere" % resource.get_class()
	elif resource is CanvasItemMaterial:
		_show_canvas_material(resource)
		preview_info += "\nResource type: %s\nPreview uses a checkerboard sprite." % resource.get_class()
	elif resource is ParticleProcessMaterial:
		var particles := GPUParticles3D.new()
		particles.process_material = resource
		var mesh := SphereMesh.new()
		mesh.radius = 0.05
		mesh.height = 0.1
		particles.draw_pass_1 = mesh
		var particle_scene := PackedScene.new()
		var error := particle_scene.pack(particles)
		particles.free()
		if error == OK and _show_scene3d_particles(particle_scene):
			preview_info += "\nResource type: ParticleProcessMaterial\nPreview uses a sample particle mesh."
		else:
			preview_message.text = "Could not create a particle material preview."
	elif resource:
		preview_info += "\nResource type: " + resource.get_class()
		_queue_preview(resource)
	else:
		if zip_entry and ext in RESOURCES + SCENES:
			preview_message.text = "Import this Godot resource or scene from the archive to preview it."
		elif not native_info.is_empty() and native_info.get("dependencies", false):
			preview_message.text = "This external Godot asset is binary or has dependencies. Import it and its dependencies into the project to preview."
		else:
			preview_message.text = "No direct preview available. Copy this file into the project and let Godot import it."
	_update_info()


func _image_from_zip(data: PackedByteArray, ext: String) -> Image:
	var image := Image.new()
	var error := ERR_UNAVAILABLE
	match ext:
		"png": error = image.load_png_from_buffer(data)
		"jpg", "jpeg": error = image.load_jpg_from_buffer(data)
		"webp": error = image.load_webp_from_buffer(data)
		"svg": error = image.load_svg_from_buffer(data)
		"bmp": error = image.load_bmp_from_buffer(data)
		"tga": error = image.load_tga_from_buffer(data)
		"exr":
			if image.has_method("load_exr_from_buffer"):
				error = image.call("load_exr_from_buffer", data)
		"ktx", "ktx2": error = image.load_ktx_from_buffer(data)
		"dds":
			if image.has_method("load_dds_from_buffer"):
				error = image.call("load_dds_from_buffer", data)
	return image if error == OK else null


func _prepare_zip_gltf(data: PackedByteArray, ext: String, entry: String) -> Dictionary:
	var json_data := data
	var json_size := 0
	if ext == "glb":
		if data.size() < 20 or data.decode_u32(0) != 0x46546c67 or data.decode_u32(4) != 2 or data.decode_u32(16) != 0x4e4f534a:
			return {"error": "Invalid GLB header."}
		json_size = data.decode_u32(12)
		if json_size > data.size() - 20:
			return {"error": "Invalid GLB JSON chunk."}
		json_data = data.slice(20, 20 + json_size)
	var parsed: Variant = JSON.parse_string(json_data.get_string_from_utf8())
	if not parsed is Dictionary:
		return {"error": "Invalid glTF JSON."}
	for section in ["buffers", "images"]:
		var items: Variant = parsed.get(section, [])
		if not items is Array:
			return {"error": "Invalid glTF " + section + "."}
		for item in items:
			if not item is Dictionary:
				return {"error": "Invalid glTF " + section + " entry."}
			if not item.has("uri"):
				continue
			if not item["uri"] is String:
				return {"error": "Invalid glTF dependency URI."}
			var uri: String = item["uri"]
			if uri.begins_with("data:"):
				continue
			uri = uri.uri_decode()
			if uri.begins_with("/") or "\\" in uri or ":" in uri:
				return {"error": "Unsafe glTF dependency: " + uri}
			var dependency := entry.get_base_dir().path_join(uri).simplify_path()
			if not _safe_zip_entry(dependency):
				return {"error": "Unsafe glTF dependency: " + uri}
			var result := _read_zip_entry(dependency)
			if result.has("error"):
				return {"error": "Cannot preview glTF dependency %s: %s" % [uri, result["error"]]}
			var mime := "application/octet-stream"
			if section == "images":
				match dependency.get_extension().to_lower():
					"png": mime = "image/png"
					"jpg", "jpeg": mime = "image/jpeg"
					"webp": mime = "image/webp"
					_: return {"error": "Unsupported glTF image dependency: " + uri}
			item["uri"] = "data:" + mime + ";base64," + Marshalls.raw_to_base64(result["data"])
	if ext != "glb":
		return {"data": JSON.stringify(parsed).to_utf8_buffer()}
	var encoded := JSON.stringify(parsed).to_utf8_buffer()
	while encoded.size() % 4 != 0:
		encoded.append(0x20)
	var output := data.slice(0, 20)
	output.encode_u32(12, encoded.size())
	output.append_array(encoded)
	output.append_array(data.slice(20 + json_size))
	output.encode_u32(8, output.size())
	return {"data": output}


func _show_texture(texture: Texture2D) -> void:
	picture.texture = texture
	picture.show()
	preview_message.hide()


func _show_shader_asset(resource: Resource, data: PackedByteArray, ext: String, zip_entry: bool) -> void:
	shader_preview_depth_fix = false
	var material: ShaderMaterial
	if resource is ShaderMaterial:
		if resource.shader != null and "#include" in resource.shader.code:
			preview_message.text = "ShaderMaterials with includes cannot be safely duplicated for preview."
			return
		material = resource.duplicate(true)
	elif resource is Shader:
		if "#include" in resource.code:
			preview_message.text = "Import shader includes into a standalone shader before previewing."
			return
		material = ShaderMaterial.new()
		material.shader = resource.duplicate(true)
	elif ext in ["gdshader", "shader"]:
		var code := data.get_string_from_utf8() if zip_entry else FileAccess.get_file_as_string(selected)
		if code.is_empty():
			preview_message.text = "Could not read shader source: " + selected
			return
		var root := _glb_library_root()
		var relative := _glb_relative_path(selected)
		if not zip_entry:
			var local := ProjectSettings.localize_path(selected)
			if local.begins_with("res://"):
				root = ProjectSettings.globalize_path("res://").simplify_path()
				relative = local.trim_prefix("res://")
		else:
			relative = selected
		var resolved := _resolve_shader_includes(code, root, relative, zip_entry, [])
		if resolved.has("error"):
			preview_message.text = str(resolved["error"])
			return
		var shader := Shader.new()
		shader.code = resolved["code"]
		material = ShaderMaterial.new()
		material.shader = shader
	else:
		preview_message.text = "Shader includes cannot be previewed alone."
		return
	if material.shader == null:
		preview_message.text = "This ShaderMaterial has no shader."
		return
	var mode := material.shader.get_mode()
	if mode not in [Shader.MODE_CANVAS_ITEM, Shader.MODE_SPATIAL]:
		preview_message.text = "Only canvas_item and spatial shaders can be previewed."
		return
	shader_original = material.duplicate(true)
	if mode == Shader.MODE_SPATIAL:
		var preview_code := _spatial_shader_preview_code(material.shader.code)
		if preview_code != material.shader.code:
			material.shader = material.shader.duplicate(true)
			material.shader.code = preview_code
			shader_preview_depth_fix = true
	shader_material = material
	if mode == Shader.MODE_CANVAS_ITEM:
		_show_canvas_material(shader_material)
		if scene2d_root != null and scene2d_root.get_child_count() > 0:
			shader_sample_polygon = scene2d_root.get_child(0) as Polygon2D
			_apply_shader_sample()
		shader_sample_button.show()
		preview_info += "\nShader preview: canvas_item"
	else:
		shader_sample_button.hide()
		var instance := MeshInstance3D.new()
		instance.mesh = SphereMesh.new()
		instance.material_override = shader_material
		_show_model(instance)
		model_axes.modulate.a = 0.2
		model_controls.hide()
		preview_info += "\nShader preview: spatial (sphere)"
	shader_parameters = ShaderParameters.new(shader_material, shader_original)
	_build_shader_uniform_controls()
	if shader_inspector != null:
		shader_inspector.edit(shader_parameters)
	shader_panel.show()
	shader_overlay_panel.visible = shader_overlay_toggle.button_pressed
	shader_overlay.show()
	_layout_shader_overlay()


func _spatial_shader_preview_code(code: String) -> String:
	var masked := code
	var comments := RegEx.new()
	comments.compile("(?s)/\\*.*?\\*/|//[^\\r\\n]*")
	var matches := comments.search_all(masked)
	for index in range(matches.size() - 1, -1, -1):
		var comment: RegExMatch = matches[index]
		masked = masked.substr(0, comment.get_start()) + " ".repeat(comment.get_end() - comment.get_start()) + masked.substr(comment.get_end())
	var alpha := RegEx.new()
	alpha.compile("\\bALPHA\\s*(?:[+*/-]?=)(?!=)")
	if alpha.search(masked) == null:
		return code
	var modes := RegEx.new()
	modes.compile("\\brender_mode\\s+([^;]*);")
	var declarations := modes.search_all(masked)
	var all_flags: Array[String] = []
	var cull_declaration: RegExMatch
	for declaration in declarations:
		var flags: PackedStringArray = declaration.get_string(1).split(",")
		for flag in flags:
			all_flags.append(flag.strip_edges())
		if "cull_disabled" in all_flags and cull_declaration == null:
			cull_declaration = declaration
	if cull_declaration == null:
		return code
	for explicit_depth in ["depth_prepass_alpha", "depth_draw_always", "depth_draw_never", "depth_draw_opaque", "depth_test_disabled", "depth_test_inverted", "blend_add", "blend_sub", "blend_mul", "blend_premul_alpha"]:
		if explicit_depth in all_flags:
			return code
	var insert_at: int = cull_declaration.get_start() + "render_mode".length()
	return code.substr(0, insert_at) + " depth_prepass_alpha," + code.substr(insert_at)


func _layout_shader_overlay() -> void:
	if shader_overlay == null or shader_overlay_panel == null:
		return
	var scale := EditorInterface.get_editor_scale()
	shader_overlay_toggle.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shader_overlay_toggle.offset_left = 6 * scale
	shader_overlay_toggle.offset_top = 6 * scale
	shader_overlay_toggle.offset_right = 100 * scale
	shader_overlay_toggle.offset_bottom = 34 * scale
	shader_overlay_panel.anchor_left = 0.0
	shader_overlay_panel.anchor_right = 0.0
	shader_overlay_panel.anchor_top = 0.0
	shader_overlay_panel.anchor_bottom = 1.0
	shader_overlay_panel.offset_left = 6 * scale
	shader_overlay_panel.offset_right = 6 * scale + minf(340 * scale, shader_overlay.size.x * 0.65)
	shader_overlay_panel.offset_top = 38 * scale
	shader_overlay_panel.offset_bottom = -6 * scale


func _add_shader_compact_button(parent: Control, button: Button, fill_width: bool) -> void:
	var holder := Control.new()
	if fill_width:
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(holder)
	holder.add_child(button)
	button.scale = Vector2(SHADER_BUTTON_WIDTH_SCALE, 1.0)
	var resize := func():
		var minimum := button.get_combined_minimum_size()
		holder.custom_minimum_size = Vector2(minimum.x * SHADER_BUTTON_WIDTH_SCALE, minimum.y)
		button.size = Vector2(maxf(minimum.x, holder.size.x if fill_width else holder.size.x / SHADER_BUTTON_WIDTH_SCALE), maxf(minimum.y, holder.size.y))
	holder.resized.connect(resize)
	button.minimum_size_changed.connect(resize)
	resize.call()


func _build_shader_uniform_controls() -> void:
	for child in shader_texture_controls.get_children():
		shader_texture_controls.remove_child(child)
		child.queue_free()
	if shader_fallback_editors != null:
		for child in shader_fallback_editors.get_children():
			shader_fallback_editors.remove_child(child)
			child.queue_free()
	for uniform in shader_material.shader.get_shader_uniform_list():
		var name: String = uniform["name"]
		if ShaderParameters.uses_texture_chooser(uniform):
			var button := Button.new()
			button.text = "Texture: " + name
			button.tooltip_text = "Choose a built-in, library, or project texture for " + name
			button.pressed.connect(_open_shader_sample_dialog.bind(name))
			_add_shader_compact_button(shader_texture_controls, button, true)
		elif shader_fallback_editors != null and uniform["type"] != TYPE_NIL:
			var editor: EditorProperty = ClassDB.call("class_call_static", "EditorInspector", "instantiate_property_editor", shader_parameters, uniform["type"], name, uniform.get("hint", PROPERTY_HINT_NONE), uniform.get("hint_string", ""), uniform.get("usage", PROPERTY_USAGE_DEFAULT))
			if editor == null:
				_set_status("Cannot create an editor for shader uniform: " + name, true)
				continue
			editor.label = name
			editor.set_object_and_property(shader_parameters, name)
			editor.property_changed.connect(func(property: StringName, value: Variant, _field: StringName, _changing: bool): shader_parameters.set(property, value))
			shader_fallback_editors.add_child(editor)
			editor.update_property()


func _create_shader_sample_dialog() -> void:
	shader_sample_dialog = ConfirmationDialog.new()
	shader_sample_dialog.title = "Choose 2D shader sample"
	shader_sample_dialog.ok_button_text = "Use sample"
	shader_sample_dialog.dialog_hide_on_ok = false
	add_child(shader_sample_dialog)
	var layout := VBoxContainer.new()
	shader_sample_dialog.add_child(layout)
	var search_row := HBoxContainer.new()
	layout.add_child(search_row)
	shader_sample_search = LineEdit.new()
	shader_sample_search.placeholder_text = "Search built-in and library textures"
	shader_sample_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shader_sample_search.text_changed.connect(func(_text: String): _populate_shader_samples())
	search_row.add_child(shader_sample_search)
	shader_sample_library_only = CheckButton.new()
	shader_sample_library_only.text = "Library only"
	shader_sample_library_only.tooltip_text = "Hide built-in textures and the original or checkerboard option."
	shader_sample_library_only.toggled.connect(func(_pressed: bool): _populate_shader_samples(true))
	search_row.add_child(shader_sample_library_only)
	var project_button := Button.new()
	project_button.text = "Project texture..."
	project_button.tooltip_text = "Choose a Texture2D resource from the current project."
	project_button.pressed.connect(func(): shader_project_texture_dialog.popup_centered_ratio(0.75))
	search_row.add_child(project_button)
	shader_project_texture_dialog = FileDialog.new()
	shader_project_texture_dialog.title = "Choose project texture"
	shader_project_texture_dialog.access = FileDialog.ACCESS_RESOURCES
	shader_project_texture_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	shader_project_texture_dialog.file_selected.connect(_select_shader_project_texture)
	shader_sample_dialog.add_child(shader_project_texture_dialog)
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(content)
	shader_sample_list = ItemList.new()
	shader_sample_list.custom_minimum_size = Vector2(110, 150) * EditorInterface.get_editor_scale()
	shader_sample_list.icon_mode = ItemList.ICON_MODE_TOP
	shader_sample_list.max_columns = 0
	shader_sample_list.fixed_column_width = int(72 * EditorInterface.get_editor_scale())
	shader_sample_list.fixed_icon_size = Vector2i(48, 48) * EditorInterface.get_editor_scale()
	shader_sample_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shader_sample_list.size_flags_stretch_ratio = 0.3
	shader_sample_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shader_sample_list.item_selected.connect(_preview_shader_sample)
	shader_sample_list.item_activated.connect(func(_index: int): _choose_shader_sample())
	content.add_child(shader_sample_list)
	var preview_column := VBoxContainer.new()
	preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_column.size_flags_stretch_ratio = 0.7
	content.add_child(preview_column)
	var preview_title := Label.new()
	preview_title.text = "Preview"
	preview_column.add_child(preview_title)
	shader_sample_preview = TextureRect.new()
	shader_sample_preview.custom_minimum_size = Vector2(100, 100) * EditorInterface.get_editor_scale()
	shader_sample_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shader_sample_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shader_sample_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_column.add_child(shader_sample_preview)
	shader_sample_preview_label = Label.new()
	shader_sample_preview_label.clip_text = true
	shader_sample_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_column.add_child(shader_sample_preview_label)
	shader_sample_error = Label.new()
	shader_sample_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(shader_sample_error)
	shader_sample_dialog.confirmed.connect(_choose_shader_sample)


func _open_shader_sample_dialog(uniform_name: String = "") -> void:
	if shader_material == null or (uniform_name.is_empty() and not is_instance_valid(shader_sample_polygon)):
		return
	shader_sample_uniform = uniform_name
	shader_sample_dialog.title = "Choose 2D shader sample" if uniform_name.is_empty() else "Choose texture for " + uniform_name
	shader_sample_error.text = ""
	shader_sample_candidates.clear()
	shader_sample_candidates.append({"label": "Checkerboard" if uniform_name.is_empty() else "Original value", "path": "", "archive": ""})
	for index in SampleTextures.NAMES.size():
		shader_sample_candidates.append({"label": "Built-in / " + SampleTextures.NAMES[index], "path": "", "archive": "", "preset": index})
	var paths: Array[String] = files.duplicate()
	if category == "Folders":
		paths.clear()
		var errors: Array[String] = []
		_collect_directory(library_dir, paths, errors)
		paths.sort()
		if not errors.is_empty():
			_set_status("Cannot read directories: " + ", ".join(errors), true)
	for path in paths:
		if not show_blacklisted_button.button_pressed and _is_blacklisted(path, false):
			continue
		if path.get_extension().to_lower() in IMAGES or "Images" in _native_categories(path):
			shader_sample_candidates.append({"label": _glb_relative_path(path), "path": path, "archive": ""})
	if _zip_view_open():
		for entry in folder_files:
			if entry.get_extension().to_lower() in IMAGES and (show_blacklisted_button.button_pressed or not _is_blacklisted(entry, true)):
				shader_sample_candidates.append({"label": viewed_folder.get_file() + " / " + entry, "path": entry, "archive": viewed_folder})
	shader_sample_search.clear()
	_populate_shader_samples()
	var desired := Vector2i(900, 550) * EditorInterface.get_editor_scale()
	if shader_sample_dialog.is_embedded():
		var viewport_size := Vector2i(get_viewport().get_visible_rect().size)
		var available := Vector2i(Vector2(viewport_size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		shader_sample_dialog.popup(Rect2i((viewport_size - popup_size) / 2, popup_size))
		shader_sample_dialog.size = popup_size
	else:
		var usable := DisplayServer.screen_get_usable_rect(get_window().current_screen)
		var available := Vector2i(Vector2(usable.size) * 0.85)
		var popup_size := Vector2i(mini(desired.x, available.x), mini(desired.y, available.y))
		shader_sample_dialog.popup(Rect2i(usable.position + (usable.size - popup_size) / 2, popup_size))
	shader_sample_search.grab_focus()


func _populate_shader_samples(preserve_selection: bool = false) -> void:
	var previous: Dictionary = {}
	var selected_items := shader_sample_list.get_selected_items()
	if preserve_selection and not selected_items.is_empty():
		previous = shader_sample_list.get_item_metadata(selected_items[0])
	var selected_index := 0
	shader_sample_thumbnail_queue.clear()
	shader_sample_list.clear()
	for candidate in shader_sample_candidates:
		if shader_sample_library_only.button_pressed and (str(candidate["path"]).is_empty() or candidate.get("project", false)):
			continue
		var label: String = candidate["label"]
		if not _fuzzy_match(shader_sample_search.text.strip_edges(), label):
			continue
		var icon: Texture2D
		if candidate.has("preset"):
			icon = _shader_preset_texture(candidate["preset"])
		else:
			icon = _grid_icon("Images", shader_sample_list.fixed_icon_size.x)
		shader_sample_list.add_item(label.get_file().strip_edges(), icon)
		var index := shader_sample_list.item_count - 1
		shader_sample_list.set_item_metadata(index, candidate)
		if not previous.is_empty() and candidate == previous:
			selected_index = index
		shader_sample_list.set_item_tooltip(index, label)
		if not candidate.has("preset") and not str(candidate["path"]).is_empty():
			var path: String = candidate["path"]
			var archive: String = candidate["archive"]
			var stamp := FileAccess.get_modified_time(archive if not archive.is_empty() else path)
			var key := "shader|%s|%s|%d|%d" % [archive, path, stamp, shader_sample_list.fixed_icon_size.x]
			if thumbnail_cache.has(key):
				shader_sample_list.set_item_icon(index, thumbnail_cache[key])
			else:
				shader_sample_thumbnail_queue.append({"index": index, "candidate": candidate, "key": key})
	if shader_sample_list.item_count > 0:
		shader_sample_list.select(selected_index)
		_preview_shader_sample(selected_index)
	else:
		shader_sample_preview.texture = null
		shader_sample_preview_label.text = "No matching textures."
		shader_sample_preview_label.tooltip_text = ""
		shader_sample_error.text = ""


func _select_shader_project_texture(path: String) -> void:
	if not path.begins_with("res://") or not ResourceLoader.exists(path) or not ResourceLoader.load(path) is Texture2D:
		_shader_sample_error("Choose a valid Texture2D resource from the project: " + path)
		return
	var candidate := {"label": "Project / " + path.trim_prefix("res://"), "path": path, "archive": "", "project": true}
	if not shader_sample_candidates.has(candidate):
		shader_sample_candidates.append(candidate)
	shader_sample_library_only.button_pressed = false
	shader_sample_search.clear()
	_populate_shader_samples()
	for index in shader_sample_list.item_count:
		if shader_sample_list.get_item_metadata(index) == candidate:
			shader_sample_list.select(index, true)
			_preview_shader_sample(index)
			break


func _load_shader_sample(candidate: Dictionary) -> Dictionary:
	var path: String = candidate["path"]
	var texture: Texture2D
	if candidate.has("preset"):
		texture = _shader_preset_texture(candidate["preset"])
	elif candidate.get("project", false):
		if path.begins_with("res://") and ResourceLoader.exists(path):
			texture = ResourceLoader.load(path) as Texture2D
		if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
			return {"error": "Cannot preview project texture: " + path}
	elif not path.is_empty():
		var archive: String = candidate["archive"]
		if not archive.is_empty():
			if not _zip_view_open() or viewed_folder != archive:
				return {"error": "The sample archive is no longer open."}
			var entry := _read_zip_entry(path)
			if entry.has("error"):
				return {"error": str(entry["error"])}
			var image := _image_from_zip(entry["data"], path.get_extension().to_lower())
			if image != null and not image.is_empty():
				texture = ImageTexture.create_from_image(image)
		else:
			var relative := _glb_relative_path(path)
			if not _safe_library_file(_glb_library_root(), relative):
				return {"error": "The sample is unavailable or outside the library: " + path}
			if path.get_extension().to_lower() in IMAGES:
				var image := Image.load_from_file(path)
				if image != null and not image.is_empty():
					texture = ImageTexture.create_from_image(image)
			var local := ProjectSettings.localize_path(path)
			if texture == null:
				var native := _native_type_info(path)
				var can_load: bool = local.begins_with("res://") or (not native.is_empty() and not native.get("dependencies", true))
				if not local.begins_with("res://") and native.get("binary", false) and ResourceLoader.exists(local):
					can_load = ResourceLoader.get_dependencies(local).is_empty()
				if can_load and ResourceLoader.exists(local):
					texture = ResourceLoader.load(local) as Texture2D
		if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
			return {"error": "Cannot preview sample image: " + path}
	elif shader_sample_uniform.is_empty():
		texture = _checkerboard_texture()
	elif shader_original != null:
		texture = shader_original.get_shader_parameter(shader_sample_uniform) as Texture2D
	return {"texture": texture}


func _preview_shader_sample(index: int) -> void:
	if index < 0 or index >= shader_sample_list.item_count:
		return
	var candidate: Dictionary = shader_sample_list.get_item_metadata(index)
	var result := _load_shader_sample(candidate)
	shader_sample_preview.texture = result.get("texture")
	shader_sample_preview_label.text = str(candidate["label"]).get_file().strip_edges()
	shader_sample_preview_label.tooltip_text = candidate["label"]
	shader_sample_error.text = str(result.get("error", ""))


func _process_shader_sample_thumbnail() -> void:
	if not shader_sample_dialog.visible or shader_sample_thumbnail_queue.is_empty():
		return
	var request: Dictionary = shader_sample_thumbnail_queue.pop_front()
	var index: int = request["index"]
	if index >= shader_sample_list.item_count or shader_sample_list.get_item_metadata(index) != request["candidate"]:
		return
	var result := _load_shader_sample(request["candidate"])
	if result.has("error"):
		shader_sample_list.set_item_tooltip(index, str(request["candidate"]["label"]) + "\n" + str(result["error"]))
		return
	var texture: Texture2D = result["texture"]
	var image := texture.get_image() if texture != null else null
	if image == null or image.is_empty():
		shader_sample_list.set_item_tooltip(index, str(request["candidate"]["label"]) + "\nCannot create a texture thumbnail.")
		return
	var pixels := shader_sample_list.fixed_icon_size.x
	var factor := minf(1.0, float(pixels) / maxf(image.get_width(), image.get_height()))
	image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var thumbnail := ImageTexture.create_from_image(image)
	if thumbnail_cache.size() >= 256:
		thumbnail_cache.erase(thumbnail_cache.keys()[0])
	thumbnail_cache[request["key"]] = thumbnail
	shader_sample_list.set_item_icon(index, thumbnail)


func _choose_shader_sample() -> void:
	var selection := shader_sample_list.get_selected_items()
	if selection.is_empty() or shader_material == null or (shader_sample_uniform.is_empty() and not is_instance_valid(shader_sample_polygon)):
		_shader_sample_error("Select a texture first.")
		return
	var candidate: Dictionary = shader_sample_list.get_item_metadata(selection[0])
	var result := _load_shader_sample(candidate)
	if result.has("error"):
		_shader_sample_error(str(result["error"]))
		return
	var texture: Texture2D = result["texture"]
	if shader_sample_uniform.is_empty():
		shader_sample_texture = null if str(candidate["path"]).is_empty() and not candidate.has("preset") else texture
		shader_sample_name = candidate["label"]
		_apply_shader_sample()
	else:
		shader_parameters.set(shader_sample_uniform, texture)
		_refresh_shader_inspector()
	shader_sample_dialog.hide()


func _shader_preset_texture(index: int) -> Texture2D:
	if not shader_sample_presets.has(index):
		shader_sample_presets[index] = SampleTextures.create(index)
	return shader_sample_presets[index]


func _shader_sample_error(message: String) -> void:
	shader_sample_error.text = message
	_set_status(message, true)


func _apply_shader_sample() -> void:
	if not is_instance_valid(shader_sample_polygon):
		return
	var texture := shader_sample_texture if shader_sample_texture != null else _checkerboard_texture()
	var dimensions := Vector2(texture.get_width(), texture.get_height())
	var size := dimensions * (128.0 / maxf(dimensions.x, dimensions.y))
	var half := size / 2.0
	shader_sample_polygon.texture = texture
	shader_sample_polygon.polygon = PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	shader_sample_polygon.uv = PackedVector2Array([Vector2.ZERO, Vector2(dimensions.x, 0), dimensions, Vector2(0, dimensions.y)])
	scene2d_bounds = Rect2(-half, size)
	shader_sample_button.text = "2D sample: " + shader_sample_name.get_file()
	shader_sample_button.tooltip_text = "Choose a built-in or library texture for the canvas shader preview\nCurrent: " + shader_sample_name
	_frame_scene2d()


func _resolve_shader_includes(code: String, root: String, path: String, zip_entry: bool, stack: Array[String]) -> Dictionary:
	if path in stack or stack.size() >= 32:
		return {"error": "Shader include cycle or nesting limit: " + path}
	var chain := stack.duplicate()
	chain.append(path)
	var pattern := RegEx.new()
	pattern.compile('(?m)^[\\t ]*#[\\t ]*include[\\t ]+"([^"\\r\\n]+)"[\\t ]*(?://[^\\r\\n]*)?$')
	var matches := pattern.search_all(code)
	for index in range(matches.size() - 1, -1, -1):
		var match_result: RegExMatch = matches[index]
		var reference := match_result.get_string(1)
		var relative := reference.trim_prefix("res://") if reference.begins_with("res://") else path.get_base_dir().path_join(reference).simplify_path()
		if not _safe_zip_entry(relative):
			return {"error": "Unsafe shader include: " + reference}
		var include_code := ""
		if zip_entry:
			var entry := _read_zip_entry(relative)
			if entry.has("error"):
				return {"error": "Cannot read shader include %s: %s" % [reference, entry["error"]]}
			include_code = entry["data"].get_string_from_utf8()
		else:
			if not _safe_library_file(root, relative):
				return {"error": "Cannot read shader include: " + reference}
			var file := FileAccess.open(root.path_join(relative), FileAccess.READ)
			if file == null:
				return {"error": "Cannot read shader include %s: %s" % [reference, error_string(FileAccess.get_open_error())]}
			include_code = file.get_as_text()
		var resolved := _resolve_shader_includes(include_code, root, relative, zip_entry, chain)
		if resolved.has("error"):
			return resolved
		code = code.substr(0, match_result.get_start()) + str(resolved["code"]) + code.substr(match_result.get_end())
	var remaining := RegEx.new()
	remaining.compile("(?m)^[\\t ]*#[\\t ]*include\\b")
	if remaining.search(code) != null:
		return {"error": "Unsupported shader include directive in " + path}
	return {"code": code}


func _reset_shader_parameters() -> void:
	if shader_material == null or shader_original == null:
		return
	for uniform in shader_material.shader.get_shader_uniform_list():
		var name: String = uniform["name"]
		shader_material.set_shader_parameter(name, shader_original.get_shader_parameter(name))
	_refresh_shader_inspector()


func _refresh_shader_inspector() -> void:
	if shader_inspector != null:
		shader_inspector.edit(null)
		shader_inspector.edit(shader_parameters)
	elif shader_fallback_editors != null:
		for editor in shader_fallback_editors.get_children():
			if editor is EditorProperty:
				editor.update_property()


func _open_shader_save_dialog() -> void:
	if shader_material == null:
		_set_status("Select a shader preview first.", true)
		return
	var folder := EditorInterface.get_current_directory()
	shader_save_dialog.current_dir = folder if folder.begins_with("res://") and DirAccess.dir_exists_absolute(folder) else "res://"
	shader_save_dialog.current_file = selected.get_file().get_basename() + "_material.tres"
	shader_save_dialog.popup_centered_ratio(0.75)


func _save_shader_material(path: String) -> void:
	if shader_material == null:
		_set_status("Select a shader preview first.", true)
		return
	if path.get_extension().to_lower() != "tres" or not _safe_import_destination(path) or not DirAccess.dir_exists_absolute(path.get_base_dir()):
		_set_status("Choose a safe .tres path in an existing project folder.", true)
		return
	if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		_set_status("The material already exists and was not overwritten: " + path, true)
		return
	var temporary := path.get_base_dir().path_join(".asset-manager-material-%d-%d.tres" % [Time.get_ticks_usec(), randi()])
	if not _safe_import_destination(temporary) or FileAccess.file_exists(temporary) or DirAccess.dir_exists_absolute(temporary):
		_set_status("Cannot create the temporary material file.", true)
		return
	var saved_material := shader_material
	if shader_preview_depth_fix:
		saved_material = shader_material.duplicate(true)
		saved_material.shader = shader_original.shader
	var error := ResourceSaver.save(saved_material, temporary)
	if error == OK:
		error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if error != OK:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		_set_status("Cannot save shader material: " + error_string(error), true)
		return
	EditorInterface.get_resource_filesystem().scan()
	_set_status("Saved shader material: " + path)


func _copy_preview_properties(state: SceneState, index: int, node: Node, full: bool) -> void:
	var properties := {}
	for property in node.get_property_list():
		if property["usage"] & PROPERTY_USAGE_STORAGE:
			properties[property["name"]] = property["type"]
	for property_index in state.get_node_property_count(index):
		var property_name := str(state.get_node_property_name(index, property_index))
		if property_name in ["script", "name", "owner", "scene_file_path", "process_mode", "process_priority", "process_physics_priority", "unique_name_in_owner"]:
			continue
		if not full and property_name not in ["position", "rotation", "rotation_degrees", "scale", "skew", "transform", "visible", "modulate", "self_modulate"]:
			continue
		if properties.has(property_name):
			var value: Variant = state.get_node_property_value(index, property_index)
			var expected: int = properties[property_name]
			var actual := typeof(value)
			if expected == TYPE_NIL or actual == expected or (expected == TYPE_OBJECT and actual == TYPE_NIL) or (expected in [TYPE_INT, TYPE_FLOAT] and actual in [TYPE_INT, TYPE_FLOAT]):
				node.set(property_name, value)


func _checkerboard_texture() -> Texture2D:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			image.set_pixel(x, y, Color(0.9, 0.9, 0.9) if (int(x / 8) + int(y / 8)) % 2 == 0 else Color(0.3, 0.45, 0.7))
	return ImageTexture.create_from_image(image)


func _show_canvas_material(material: Material) -> void:
	var polygon := Polygon2D.new()
	polygon.polygon = PackedVector2Array([Vector2(-64, -64), Vector2(64, -64), Vector2(64, 64), Vector2(-64, 64)])
	polygon.uv = PackedVector2Array([Vector2.ZERO, Vector2(64, 0), Vector2(64, 64), Vector2(0, 64)])
	polygon.texture = _checkerboard_texture()
	polygon.material = material
	var scene := PackedScene.new()
	var error := scene.pack(polygon)
	polygon.free()
	if error != OK or not _show_scene2d(scene):
		preview_message.text = "Could not create a canvas material preview."


func _show_scene2d(scene: PackedScene) -> bool:
	var state := scene.get_state()
	var supported := false
	for index in state.get_node_count():
		if state.get_node_type(index) in ["Polygon2D", "GPUParticles2D", "CPUParticles2D"]:
			supported = true
			break
	if not supported:
		return false
	scene2d_root = Node2D.new()
	scene2d_viewport.add_child(scene2d_root)
	var nodes := {".": scene2d_root}
	var bounds := Rect2()
	var has_bounds := false
	var count := 0
	for index in state.get_node_count():
		var path := str(state.get_node_path(index))
		var kind := str(state.get_node_type(index))
		var node: Node2D
		match kind:
			"Polygon2D": node = Polygon2D.new()
			"GPUParticles2D": node = GPUParticles2D.new()
			"CPUParticles2D": node = CPUParticles2D.new()
			_: node = Node2D.new()
		if path == ".":
			scene2d_root.add_child(node)
		else:
			var parent_path := path.get_base_dir()
			if parent_path.is_empty():
				parent_path = "."
			var parent: Node2D = nodes.get(parent_path, scene2d_root)
			parent.add_child(node)
		nodes[path] = node
		_copy_preview_properties(state, index, node, kind in ["Polygon2D", "GPUParticles2D", "CPUParticles2D"])
		if node is Polygon2D:
			count += 1
			for point in node.polygon:
				var position: Vector2 = node.global_transform * point
				if not has_bounds:
					bounds = Rect2(position, Vector2.ZERO)
					has_bounds = true
				else:
					bounds = bounds.expand(position)
		elif node is GPUParticles2D or node is CPUParticles2D:
			count += 1
			var particle_rect: Rect2 = node.visibility_rect if node is GPUParticles2D else Rect2(-100, -100, 200, 200)
			for point in [particle_rect.position, particle_rect.end, Vector2(particle_rect.position.x, particle_rect.end.y), Vector2(particle_rect.end.x, particle_rect.position.y)]:
				var position: Vector2 = node.global_transform * point
				if not has_bounds:
					bounds = Rect2(position, Vector2.ZERO)
					has_bounds = true
				else:
					bounds = bounds.expand(position)
	scene2d_bounds = bounds if has_bounds else Rect2(-50, -50, 100, 100)
	scene2d_camera = Camera2D.new()
	scene2d_root.add_child(scene2d_camera)
	scene2d_camera.make_current()
	scene2d_container.show()
	preview_message.hide()
	preview_info += "\n2D preview: %d polygon/particle nodes" % count
	call_deferred("_frame_scene2d")
	return true


func _show_scene3d_particles(scene: PackedScene) -> bool:
	var state := scene.get_state()
	var supported := false
	for index in state.get_node_count():
		if state.get_node_type(index) in ["GPUParticles3D", "CPUParticles3D"]:
			supported = true
			break
	if not supported:
		return false
	model_root = Node3D.new()
	model_viewport.add_child(model_root)
	model_pivot = Node3D.new()
	model_root.add_child(model_pivot)
	model_orientation = Node3D.new()
	model_pivot.add_child(model_orientation)
	var offset := Node3D.new()
	model_orientation.add_child(offset)
	var nodes := {".": offset}
	var bounds := AABB()
	var has_bounds := false
	var count := 0
	for index in state.get_node_count():
		var path := str(state.get_node_path(index))
		var kind := str(state.get_node_type(index))
		var node: Node3D
		match kind:
			"GPUParticles3D": node = GPUParticles3D.new()
			"CPUParticles3D": node = CPUParticles3D.new()
			_: node = Node3D.new()
		if path == ".":
			offset.add_child(node)
		else:
			var parent_path := path.get_base_dir()
			if parent_path.is_empty():
				parent_path = "."
			var parent: Node3D = nodes.get(parent_path, offset)
			parent.add_child(node)
		nodes[path] = node
		_copy_preview_properties(state, index, node, kind in ["GPUParticles3D", "CPUParticles3D"])
		if node is GPUParticles3D or node is CPUParticles3D:
			count += 1
			var particle_bounds: AABB = node.visibility_aabb if node is GPUParticles3D else AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
			for corner in 8:
				var position: Vector3 = node.global_transform * particle_bounds.get_endpoint(corner)
				if not has_bounds:
					bounds = AABB(position, Vector3.ZERO)
					has_bounds = true
				else:
					bounds = bounds.expand(position)
	model_center = bounds.get_center()
	model_bounds_size = bounds.size
	model_radius = maxf(bounds.size.length() * 0.5, 0.01)
	model_pivot.position = model_center
	offset.position = -model_center
	model_camera = Camera3D.new()
	model_camera.fov = MODEL_PREVIEW_FOV
	model_root.add_child(model_camera)
	model_camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	model_root.add_child(light)
	var environment := WorldEnvironment.new()
	model_environment = Environment.new()
	environment.environment = model_environment
	model_environment.background_mode = Environment.BG_COLOR
	model_environment.background_color = model_background.color
	model_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	model_environment.ambient_light_color = Color.WHITE
	model_environment.ambient_light_energy = 0.6
	model_root.add_child(environment)
	model_grid = ModelGrid.new()
	model_orientation.add_child(model_grid)
	model_grid.configure(model_center, model_bounds_size, model_radius, model_grid_units.button_pressed)
	model_grid.visible = model_grid_button.button_pressed
	model_axes.model_orientation = model_orientation
	model_axes.camera = model_camera
	preview_info += "\n3D preview: %d particle nodes\nApproximate bounds: %s x %s x %s m" % [count, String.num(bounds.size.x, 6), String.num(bounds.size.y, 6), String.num(bounds.size.z, 6)]
	preview_message.hide()
	model_container.show()
	model_axes.show()
	_update_model_save_button()
	model_controls.show()
	model_actions.hide()
	model_scale_controls.hide()
	model_wireframe.hide()
	model_normals.hide()
	model_background.hide()
	model_statistics.hide()
	model_animation_controls.hide()
	model_container.tooltip_text = "3D particle preview: left-drag to rotate, middle-drag to pan, scroll to zoom"
	_set_model_forward(0)
	call_deferred("_frame_model")
	return true


func _frame_scene2d() -> void:
	if scene2d_camera == null or not scene2d_container.visible:
		return
	var available := scene2d_container.size
	if available.x <= 0.0 or available.y <= 0.0:
		return
	var dimensions := Vector2(maxf(scene2d_bounds.size.x, 1.0), maxf(scene2d_bounds.size.y, 1.0))
	var zoom := minf(available.x / dimensions.x, available.y / dimensions.y) * 0.85
	scene2d_camera.position = scene2d_bounds.get_center()
	scene2d_camera.zoom = Vector2.ONE * clampf(zoom, 0.001, 100.0)


func _show_model(scene: Node, include_reset: bool = false) -> void:
	var importer_meshes: Dictionary = {}
	_add_importer_meshes(scene, importer_meshes)
	model_root = Node3D.new()
	model_viewport.add_child(model_root)
	model_pivot = Node3D.new()
	model_root.add_child(model_pivot)
	model_orientation = Node3D.new()
	model_pivot.add_child(model_orientation)
	model_scale_node = Node3D.new()
	model_orientation.add_child(model_scale_node)
	var offset := Node3D.new()
	model_scale_node.add_child(offset)
	offset.add_child(scene)
	_collect_animations(scene, importer_meshes, include_reset)
	if not model_animations.is_empty():
		_cycle_animation(1)
		var animation_player: AnimationPlayer = model_animations[animation_index]["player"]
		animation_player.advance(0.0)
	var bounds: Array[AABB] = []
	_collect_mesh_bounds(scene, Transform3D.IDENTITY, bounds)
	if bounds.is_empty():
		model_root.free()
		model_root = null
		model_pivot = null
		model_orientation = null
		model_animations.clear()
		model_animation_players.clear()
		animation_index = -1
		preview_message.text = "This 3D file contains no visible meshes."
		return
	preview_model = scene
	var combined := bounds[0]
	for i in range(1, bounds.size()):
		combined = combined.merge(bounds[i])
	model_center = combined.get_center()
	model_base_bounds_size = combined.size
	model_bounds_size = combined.size
	model_radius = maxf(combined.size.length() * 0.5, 0.01)
	model_pivot.position = model_center
	offset.position = -model_center
	model_camera = Camera3D.new()
	model_camera.fov = MODEL_PREVIEW_FOV
	model_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	model_root.add_child(model_camera)
	model_camera.far = maxf(model_radius * 100.0, 100.0)
	model_camera.current = true
	model_axes.model_orientation = model_orientation
	model_axes.camera = model_camera
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	model_root.add_child(light)
	var environment := WorldEnvironment.new()
	model_environment = Environment.new()
	environment.environment = model_environment
	model_environment.background_mode = Environment.BG_COLOR
	model_environment.background_color = model_background.color
	model_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	model_environment.ambient_light_color = Color.WHITE
	model_environment.ambient_light_energy = 0.6
	model_root.add_child(environment)
	model_grid = ModelGrid.new()
	model_orientation.add_child(model_grid)
	model_grid.configure(model_center, model_bounds_size, model_radius, model_grid_units.button_pressed)
	model_grid.visible = model_grid_button.button_pressed
	var statistics := ModelDebug.mesh_statistics(scene)
	model_mesh_statistics = statistics
	model_statistics.text = "Vertices: %d   Polygons: %d   Faces: %d\nWidth: %s m   Height: %s m   Depth: %s m" % [statistics["vertices"], statistics["triangles"], statistics["triangles"], String.num(combined.size.x, 6), String.num(combined.size.y, 6), String.num(combined.size.z, 6)]
	model_statistics.tooltip_text = "Vertices are stored surface vertices per visible mesh instance. Polygons and faces count imported triangles."
	preview_info += "\nMeshes: %d\nVertices: %d\nPolygons (triangles): %d\nFaces (triangles): %d\nBounds: %s x %s x %s" % [statistics["meshes"], statistics["vertices"], statistics["triangles"], statistics["triangles"], String.num(combined.size.x, 6), String.num(combined.size.y, 6), String.num(combined.size.z, 6)]
	preview_message.hide()
	model_container.show()
	model_axes.show()
	_update_model_save_button()
	model_controls.show()
	model_actions.show()
	model_scale_controls.show()
	_update_model_scale_controls()
	var saved_scale := _selected_glb_scale()
	if not is_equal_approx(saved_scale, 1.0):
		_change_model_scale(saved_scale, false)
	model_wireframe.show()
	model_normals.show()
	model_background.show()
	model_statistics.show()
	model_animation_controls.show()
	_set_model_forward(model_forward.selected)
	_update_model_debug(false)
	call_deferred("_frame_model")
	if model_animations.is_empty():
		animation_label.text = "No animations"
		animation_label.tooltip_text = "No animation clips were found in this model. Separate animation files are not combined."
		preview_info += "\nAnimations: 0"
		previous_animation.disabled = true
		next_animation.disabled = true
	else:
		preview_info += "\nAnimations: %d" % model_animations.size()
		previous_animation.disabled = model_animations.size() < 2
		next_animation.disabled = model_animations.size() < 2


func _toggle_model_grid(pressed: bool) -> void:
	if is_instance_valid(model_grid):
		model_grid.visible = pressed


func _load_tags() -> void:
	if not FileAccess.file_exists(TAGS_PATH):
		return
	var file := FileAccess.open(TAGS_PATH, FileAccess.READ)
	if file == null:
		tags_error = "Cannot read tags: " + error_string(FileAccess.get_open_error())
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary or json.data.get("version") != 1 or not json.data.get("libraries") is Dictionary:
		tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
		return
	for root in json.data["libraries"]:
		var library: Variant = json.data["libraries"][root]
		if not root is String or not library is Dictionary:
			tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
			return
		var names: Dictionary = {}
		for name in library:
			var tag: Variant = library[name]
			if not name is String or name.is_empty() or name != name.strip_edges() or names.has(name.to_lower()) or not tag is Dictionary or not tag.get("files") is Dictionary or not tag.get("archives") is Dictionary:
				tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
				return
			names[name.to_lower()] = true
			for path in tag["files"]:
				if not path is String or not _safe_zip_entry(path) or tag["files"][path] != true:
					tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
					return
			for archive in tag["archives"]:
				if not archive is String or not _safe_zip_entry(archive) or not tag["archives"][archive] is Dictionary:
					tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
					return
				for entry in tag["archives"][archive]:
					if not entry is String or not _safe_zip_entry(entry) or tag["archives"][archive][entry] != true:
						tags_error = "Invalid tags file; it has not been overwritten: " + TAGS_PATH
						return
	tags = json.data["libraries"]


func _library_tags() -> Dictionary:
	return tags.get(_glb_library_root(), {})


func _save_tags(data: Dictionary) -> String:
	return _save_asset_data(TAGS_PATH, {"version": 1, "libraries": data}, "tags")


func _open_tag_dialog() -> void:
	if not tags_error.is_empty():
		_set_status(tags_error, true)
		return
	if _glb_library_root().is_empty() or not DirAccess.dir_exists_absolute(library_dir):
		_set_status("Choose an available library before creating a tag.", true)
		return
	tag_pending_data = _selected_tag_data()
	tag_input.clear()
	tag_error.text = ""
	var desired := Vector2i(Vector2(320, 130) * EditorInterface.get_editor_scale())
	var center := Vector2i(get_screen_position() + size * 0.5)
	tag_dialog.popup(Rect2i(center - desired / 2, desired))
	tag_input.grab_focus()


func _tag_creation_error(message: String) -> void:
	tag_error.text = message
	tag_error.tooltip_text = message
	_set_status(message, true)


func _create_tag() -> void:
	if not tag_dialog.visible:
		return
	if not tags_error.is_empty():
		_tag_creation_error(tags_error)
		return
	var root := _glb_library_root()
	if root.is_empty() or not DirAccess.dir_exists_absolute(root):
		_tag_creation_error("Choose an available library before creating a tag.")
		return
	var name := tag_input.text.strip_edges()
	if name.is_empty():
		_tag_creation_error("Enter a tag name.")
		return
	for existing in _library_tags():
		if existing.to_lower() == name.to_lower():
			_tag_creation_error("A tag with this name already exists.")
			return
	var selection := {}
	if not tag_pending_data.is_empty():
		selection = _validate_tag_data(tag_pending_data)
		if selection.has("error"):
			_tag_creation_error(selection["error"])
			return
	var updated := tags.duplicate(true)
	if not updated.has(root):
		updated[root] = {}
	updated[root][name] = {"files": {}, "archives": {}}
	if not selection.is_empty():
		var entries: Dictionary = updated[root][name]["files"]
		if not selection["archive"].is_empty():
			entries = {}
			updated[root][name]["archives"][selection["archive"]] = entries
		for key in selection["keys"]:
			entries[key] = true
	var error := _save_tags(updated)
	if not error.is_empty():
		_tag_creation_error(error)
		return
	tags = updated
	tag_input.clear()
	tag_pending_data.clear()
	tag_dialog.hide()
	_refresh_tag_views()
	_set_status("Created tag: " + name)


func _tagged_archive_entries(archive: String) -> Dictionary:
	var entries: Dictionary = {}
	for name in _library_tags():
		if not selected_tag.is_empty() and name != selected_tag:
			continue
		entries.merge(_library_tags()[name]["archives"].get(archive, {}), true)
	return entries


func _tag_display_paths() -> Array[String]:
	var paths: Dictionary = {}
	for name in _library_tags():
		if not selected_tag.is_empty() and name != selected_tag:
			continue
		var tag: Dictionary = _library_tags()[name]
		paths.merge(tag["files"], true)
		for archive in tag["archives"]:
			if not tag["archives"][archive].is_empty():
				paths[archive] = true
	var result: Array[String] = []
	for path in paths:
		if _safe_library_file(_glb_library_root(), path):
			result.append(library_dir.path_join(path))
	return result


func _tag_drag_data(paths: Array[String], target: ItemList) -> Dictionary:
	if _glb_library_root().is_empty() or paths.is_empty() or (target == list and category == "Folders"):
		return {}
	var zip := _zip_view_open() and target == folder_list
	return {"root": _glb_library_root(), "archive": _glb_relative_path(viewed_folder) if zip else "", "paths": paths.duplicate()}


func _selected_tag_data() -> Dictionary:
	var paths: Array[String] = []
	for index in active_list.get_selected_items():
		paths.append(str(active_list.get_item_metadata(index)))
	return _tag_drag_data(paths, active_list)


func _tag_contains(tag: Dictionary, path: String, archive: String) -> bool:
	if archive.is_empty():
		return tag["files"].has(_glb_relative_path(path))
	return tag["archives"].get(archive, {}).has(path)


func _populate_tag_menu() -> void:
	tag_menu.clear()
	tag_menu_names.clear()
	var data := _selected_tag_data()
	var names: Array = _library_tags().keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	for name in names:
		var index := tag_menu_names.size()
		tag_menu_names.append(name)
		tag_menu.add_check_item(name, index)
		var all_tagged := not data.is_empty()
		if all_tagged:
			for path in data["paths"]:
				if not _tag_contains(_library_tags()[name], path, data["archive"]):
					all_tagged = false
					break
		tag_menu.set_item_checked(index, all_tagged)


func _tag_menu_action(id: int) -> void:
	if id < 0 or id >= tag_menu_names.size():
		return
	_apply_tag(tag_menu_names[id], _selected_tag_data(), not tag_menu.is_item_checked(id))


func _can_drop_tag(position: Vector2, data: Variant) -> bool:
	if not data is Dictionary or not data.get("asset_manager_tags") is Dictionary or not tags_error.is_empty():
		return false
	var payload: Dictionary = data["asset_manager_tags"]
	var item := category_tree.get_item_at_position(position)
	if item == null or payload.get("root") != _glb_library_root():
		return false
	var metadata: Variant = item.get_metadata(0)
	return metadata is Dictionary and metadata.get("category") == "Tags" and not str(metadata.get("tag", "")).is_empty()


func _drop_tag(position: Vector2, data: Variant) -> void:
	if not _can_drop_tag(position, data):
		return
	var item := category_tree.get_item_at_position(position)
	_apply_tag(str(item.get_metadata(0)["tag"]), data["asset_manager_tags"], true)


func _apply_tag(name: String, data: Dictionary, add: bool) -> void:
	var root := _glb_library_root()
	if not tags_error.is_empty():
		_set_status(tags_error, true)
		return
	if root.is_empty() or data.get("root") != root or not _library_tags().has(name) or not data.get("paths") is Array or data["paths"].is_empty():
		_set_status("Select library files and an existing tag.", true)
		return
	var selection := _validate_tag_data(data)
	if selection.has("error"):
		_set_status(selection["error"], true)
		return
	var archive: String = selection["archive"]
	var keys: Array[String] = selection["keys"]
	var updated := tags.duplicate(true)
	var tag: Dictionary = updated[root][name]
	var entries: Dictionary = tag["files"]
	if not archive.is_empty():
		if not tag["archives"].has(archive):
			tag["archives"][archive] = {}
		entries = tag["archives"][archive]
	var changed := 0
	for key in keys:
		if add and not entries.has(key):
			entries[key] = true
			changed += 1
		elif not add and entries.erase(key):
			changed += 1
	if not archive.is_empty() and entries.is_empty():
		tag["archives"].erase(archive)
	if changed == 0:
		_set_status("No tag assignments changed.")
		return
	var error := _save_tags(updated)
	if not error.is_empty():
		_set_status(error, true)
		return
	tags = updated
	_refresh_tag_views()
	_set_status("%s tag '%s' for %d file%s." % ["Added" if add else "Removed", name, changed, "" if changed == 1 else "s"])


func _validate_tag_data(data: Dictionary) -> Dictionary:
	var root := _glb_library_root()
	if root.is_empty() or data.get("root") != root or not data.get("paths") is Array or data["paths"].is_empty():
		return {"error": "Select files in the current library."}
	var archive := str(data.get("archive", ""))
	var zip_entries: Dictionary = {}
	if not archive.is_empty():
		if not _safe_zip_entry(archive) or not _safe_library_file(root, archive):
			return {"error": "Cannot tag an unavailable ZIP archive."}
		var reader := ZIPReader.new()
		var error := reader.open(root.path_join(archive))
		if error != OK:
			return {"error": "Cannot read ZIP archive for tagging: " + error_string(error)}
		for entry in reader.get_files():
			zip_entries[entry] = zip_entries.get(entry, 0) + 1
		reader.close()
	var keys: Array[String] = []
	for path in data["paths"]:
		if not path is String:
			return {"error": "Invalid file selected for tagging."}
		var key: String = _glb_relative_path(path) if archive.is_empty() else path
		if not _safe_zip_entry(key) or (archive.is_empty() and not _safe_library_file(root, key)) or (not archive.is_empty() and zip_entries.get(key, 0) != 1):
			return {"error": "Cannot tag an unavailable library file: " + path}
		keys.append(key)
	return {"archive": archive, "keys": keys}


func _refresh_tag_views() -> void:
	if category == "Tags" and folder_list.visible:
		folder_files.assign(_tagged_archive_entries(_glb_relative_path(viewed_folder)).keys())
		if viewed_folder not in _tag_display_paths():
			_close_folder_files()
	_populate()
	if folder_list.visible:
		_populate_folder_files()


func _load_blacklist() -> void:
	if not FileAccess.file_exists(BLACKLIST_PATH):
		return
	var file := FileAccess.open(BLACKLIST_PATH, FileAccess.READ)
	if file == null:
		blacklist_error = "Cannot read blacklist: " + error_string(FileAccess.get_open_error())
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary or json.data.get("version") != 1 or not json.data.get("libraries") is Dictionary:
		blacklist_error = "Invalid blacklist file; it has not been overwritten: " + BLACKLIST_PATH
		return
	for root in json.data["libraries"]:
		var library: Variant = json.data["libraries"][root]
		if not root is String or not library is Dictionary or not library.get("files") is Dictionary or not library.get("archives") is Dictionary:
			blacklist_error = "Invalid blacklist file; it has not been overwritten: " + BLACKLIST_PATH
			return
		for path in library["files"]:
			if not path is String or not _safe_zip_entry(path) or library["files"][path] != true:
				blacklist_error = "Invalid blacklist file; it has not been overwritten: " + BLACKLIST_PATH
				return
		for archive in library["archives"]:
			if not archive is String or not _safe_zip_entry(archive) or not library["archives"][archive] is Dictionary:
				blacklist_error = "Invalid blacklist file; it has not been overwritten: " + BLACKLIST_PATH
				return
			for entry in library["archives"][archive]:
				if not entry is String or not _safe_zip_entry(entry) or library["archives"][archive][entry] != true:
					blacklist_error = "Invalid blacklist file; it has not been overwritten: " + BLACKLIST_PATH
					return
	blacklist = json.data["libraries"]


func _is_blacklisted(path: String, zip_entry: bool) -> bool:
	var library: Dictionary = blacklist.get(_glb_library_root(), {})
	if library.is_empty():
		return false
	if zip_entry:
		var archive := _glb_relative_path(viewed_folder)
		var entries: Dictionary = library["archives"].get(archive, {})
		return entries.has(path)
	return library["files"].has(_glb_relative_path(path))


func _save_blacklist(data: Dictionary) -> String:
	return _save_asset_data(BLACKLIST_PATH, {"version": 1, "libraries": data}, "blacklist")


func _save_asset_data(path: String, data: Dictionary, label: String) -> String:
	var directory_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if directory_error != OK:
		return "Cannot create Asset Manager data folder: " + error_string(directory_error)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return "Cannot save " + label + ": " + error_string(FileAccess.get_open_error())
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if error != OK:
		return "Cannot save " + label + ": " + error_string(error)
	return ""


func _blacklist_path_presence(root: String, relative: String, cache: Dictionary) -> Dictionary:
	var directory := root
	var components := relative.split("/")
	for index in components.size():
		if not cache.has(directory):
			var dir := DirAccess.open(directory)
			if dir == null:
				cache[directory] = {"error": "Cannot check blacklist directory %s: %s" % [directory, error_string(DirAccess.get_open_error())]}
			else:
				var error := dir.list_dir_begin()
				if error != OK:
					cache[directory] = {"error": "Cannot check blacklist directory %s: %s" % [directory, error_string(error)]}
				else:
					var entries: Dictionary = {}
					var name := dir.get_next()
					while not name.is_empty():
						entries[name] = {"directory": dir.current_is_dir(), "link": dir.is_link(name)}
						name = dir.get_next()
					dir.list_dir_end()
					cache[directory] = {"entries": entries}
		var listing: Dictionary = cache[directory]
		if listing.has("error"):
			return listing
		var key: String = components[index]
		if not listing["entries"].has(key) and OS.get_name() in ["Windows", "macOS"]:
			var matches: Array[String] = []
			for name in listing["entries"]:
				if name.to_lower() == key.to_lower():
					matches.append(name)
			if matches.size() > 1:
				return {"error": "Cannot unambiguously check blacklisted path: " + directory.path_join(key)}
			if not matches.is_empty():
				key = matches[0]
		var entry: Dictionary = listing["entries"].get(key, {})
		if entry.is_empty():
			return {"exists": false}
		if entry["link"]:
			return {"error": "Cannot safely check blacklisted link: " + directory.path_join(key)}
		if index == components.size() - 1:
			return {"exists": not entry["directory"]}
		if not entry["directory"]:
			return {"exists": false}
		directory = directory.path_join(key)
	return {"exists": false}


func _prune_missing_blacklist_entries() -> void:
	var root := _glb_library_root()
	if checking_blacklist or root.is_empty() or not blacklist_error.is_empty() or not blacklist.has(root):
		return
	checking_blacklist = true
	var updated := blacklist.duplicate(true)
	var library: Dictionary = updated[root]
	var cache: Dictionary = {}
	var problems: Array[String] = []
	var missing_paths: Dictionary = {}
	var missing_zip_entries: Dictionary = {}
	var removed := 0
	for path in library["files"].keys():
		var result := _blacklist_path_presence(root, path, cache)
		if result.has("error"):
			if result["error"] not in problems:
				problems.append(result["error"])
		elif not result["exists"]:
			library["files"].erase(path)
			missing_paths[path] = true
			removed += 1
	for archive in library["archives"].keys():
		var result := _blacklist_path_presence(root, archive, cache)
		if result.has("error"):
			if result["error"] not in problems:
				problems.append(result["error"])
			continue
		var entries: Dictionary = library["archives"][archive]
		if not result["exists"]:
			removed += entries.size()
			missing_paths[archive] = true
			library["archives"].erase(archive)
			continue
		var reader := ZIPReader.new()
		var error := reader.open(root.path_join(archive))
		if error != OK:
			problems.append("Cannot check blacklisted ZIP entries in %s: %s" % [archive, error_string(error)])
			continue
		var existing := {}
		for entry in reader.get_files():
			existing[entry] = true
		reader.close()
		for entry in entries.keys():
			if not existing.has(entry):
				entries.erase(entry)
				if not missing_zip_entries.has(archive):
					missing_zip_entries[archive] = {}
				missing_zip_entries[archive][entry] = true
				removed += 1
		if entries.is_empty():
			library["archives"].erase(archive)
	if removed > 0:
		if library["files"].is_empty() and library["archives"].is_empty():
			updated.erase(root)
		var error := _save_blacklist(updated)
		if not error.is_empty():
			problems.append(error)
		else:
			blacklist = updated
			for path in files.duplicate():
				if missing_paths.has(_glb_relative_path(path)):
					files.erase(path)
			if folder_list.visible:
				var viewed_key := _glb_relative_path(viewed_folder)
				if _zip_view_open() and missing_paths.has(viewed_key):
					_close_folder_files()
				else:
					for path in folder_files.duplicate():
						if (_zip_view_open() and missing_zip_entries.get(viewed_key, {}).has(path)) or (not _zip_view_open() and missing_paths.has(_glb_relative_path(path))):
							folder_files.erase(path)
			_refresh_blacklist_views()
			_set_status("Removed %d missing %s from the blacklist." % [removed, "entry" if removed == 1 else "entries"])
	if not problems.is_empty():
		_set_status("Blacklist check incomplete: " + "; ".join(problems), true)
	checking_blacklist = false


func _refresh_blacklist_views() -> void:
	if category == "ZIP" and folder_list.visible and not show_blacklisted_button.button_pressed and _is_blacklisted(viewed_folder, false):
		_close_folder_files()
	if category == "Tags" and folder_list.visible and not show_blacklisted_button.button_pressed and _is_blacklisted(viewed_folder, false):
		_close_folder_files()
	if category == "Blacklisted" and folder_list.visible:
		var library: Dictionary = blacklist.get(_glb_library_root(), {})
		var archives: Dictionary = library.get("archives", {})
		folder_files.assign(archives.get(_glb_relative_path(viewed_folder), {}).keys())
		if viewed_folder not in _blacklist_display_paths():
			_close_folder_files()
	_populate()
	if folder_list.visible:
		_populate_folder_files()


func _toggle_blacklisted_visibility(show: bool) -> void:
	EditorInterface.get_editor_settings().set_project_metadata("asset_manager", "show_blacklisted", show)
	_refresh_blacklist_views()
	if not blacklist_error.is_empty():
		_set_status(blacklist_error, true)


func _set_selected_blacklisted(blocked: bool) -> void:
	if not blacklist_error.is_empty():
		_set_status(blacklist_error, true)
		return
	if _active_category() == "Folders":
		_set_status("Select files, not folders, to change the blacklist.", true)
		return
	var root := _glb_library_root()
	var zip_entry := _zip_view_open() and active_list == folder_list
	var archive := _glb_relative_path(viewed_folder) if zip_entry else ""
	if root.is_empty() or (zip_entry and archive.is_empty()):
		_set_status("Choose a library before changing the blacklist.", true)
		return
	var updated := blacklist.duplicate(true)
	if not updated.has(root):
		updated[root] = {"files": {}, "archives": {}}
	var library: Dictionary = updated[root]
	var entries: Dictionary = library["files"]
	if zip_entry:
		if not library["archives"].has(archive):
			library["archives"][archive] = {}
		entries = library["archives"][archive]
	var changed := 0
	for index in active_list.get_selected_items():
		var path := str(active_list.get_item_metadata(index))
		var key := path if zip_entry and _safe_zip_entry(path) else _glb_relative_path(path) if not zip_entry else ""
		if key.is_empty():
			_set_status("Cannot blacklist a file outside the selected library: " + path, true)
			return
		if blocked and not entries.has(key):
			entries[key] = true
			changed += 1
		elif not blocked and entries.has(key):
			entries.erase(key)
			changed += 1
	if changed == 0:
		_set_status("Select files to " + ("blacklist." if blocked else "remove from the blacklist."))
		return
	if zip_entry and entries.is_empty():
		library["archives"].erase(archive)
	if library["files"].is_empty() and library["archives"].is_empty():
		updated.erase(root)
	var error := _save_blacklist(updated)
	if not error.is_empty():
		_set_status(error, true)
		return
	blacklist = updated
	_refresh_blacklist_views()
	_set_status("%d file%s %s." % [changed, "" if changed == 1 else "s", "blacklisted" if blocked else "removed from the blacklist"])


func _load_glb_scales() -> void:
	var path := GLB_SCALES_PATH
	if not FileAccess.file_exists(path) and FileAccess.file_exists(LEGACY_GLB_SCALES_PATH):
		path = LEGACY_GLB_SCALES_PATH
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		glb_scales_error = "Cannot read GLB scales: " + error_string(FileAccess.get_open_error())
		return
	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	if error != OK or not json.data is Dictionary or json.data.get("version") != 1 or not json.data.get("libraries") is Dictionary:
		glb_scales_error = "Invalid GLB scale file; it has not been overwritten: " + path
		return
	for library in json.data["libraries"].values():
		if not library is Dictionary or not library.get("files") is Dictionary or not library.get("archives") is Dictionary:
			glb_scales_error = "Invalid GLB scale file; it has not been overwritten: " + path
			return
		for value in library["files"].values():
			if not _valid_glb_scale(value):
				glb_scales_error = "Invalid GLB scale file; it has not been overwritten: " + path
				return
		for archive in library["archives"].values():
			if not archive is Dictionary:
				glb_scales_error = "Invalid GLB scale file; it has not been overwritten: " + path
				return
			for value in archive.values():
				if not _valid_glb_scale(value):
					glb_scales_error = "Invalid GLB scale file; it has not been overwritten: " + path
					return
	glb_scales = json.data["libraries"]
	if path == LEGACY_GLB_SCALES_PATH:
		_mark_glb_scales_dirty()


func _valid_glb_scale(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and float(value) >= 0.001 and float(value) <= 1000.0


func _glb_library_root() -> String:
	if library_dir.is_empty():
		return ""
	var root := ProjectSettings.globalize_path(library_dir).replace("\\", "/").simplify_path()
	if root == "/" or (root.length() == 3 and root.substr(1) == ":/"):
		return root
	return root.trim_suffix("/")


func _glb_relative_path(path: String) -> String:
	var root := _glb_library_root()
	var full := ProjectSettings.globalize_path(path).replace("\\", "/").simplify_path()
	var prefix := root.trim_suffix("/") + "/"
	if root.is_empty() or not full.begins_with(prefix):
		return ""
	return full.substr(prefix.length())


func _glb_library_scales() -> Dictionary:
	var root := _glb_library_root()
	if root.is_empty() or not glb_scales_error.is_empty():
		return {}
	if not glb_scales.has(root):
		glb_scales[root] = {"files": {}, "archives": {}}
	return glb_scales[root]


func _mark_glb_scales_dirty() -> void:
	glb_scales_dirty = true
	glb_scales_delay = 0.5


func _register_library_glbs(paths: Array[String]) -> void:
	var library := _glb_library_scales()
	if library.is_empty():
		return
	var scales: Dictionary = library["files"]
	for path in paths:
		if path.get_extension().to_lower() != "glb":
			continue
		var relative := _glb_relative_path(path)
		if not relative.is_empty() and not scales.has(relative):
			scales[relative] = 1.0
			_mark_glb_scales_dirty()


func _selected_glb_scales() -> Dictionary:
	if selected.get_extension().to_lower() != "glb":
		return {}
	var library := _glb_library_scales()
	if library.is_empty():
		return {}
	if _zip_view_open() and active_list == folder_list:
		var archive := _glb_relative_path(viewed_folder)
		if archive.is_empty() or not _safe_zip_entry(selected):
			return {}
		var archives: Dictionary = library["archives"]
		if not archives.has(archive):
			archives[archive] = {}
		return archives[archive]
	return library["files"] if not _glb_relative_path(selected).is_empty() else {}


func _selected_glb_scale_key() -> String:
	if _zip_view_open() and active_list == folder_list:
		return selected if not _glb_relative_path(viewed_folder).is_empty() and _safe_zip_entry(selected) else ""
	return _glb_relative_path(selected)


func _selected_glb_scale() -> float:
	if selected.get_extension().to_lower() != "glb":
		return 1.0
	var key := _selected_glb_scale_key()
	if key.is_empty():
		return 1.0
	if not glb_scales_error.is_empty():
		_set_status(glb_scales_error, true)
		return 1.0
	var scales := _selected_glb_scales()
	if not scales.has(key):
		scales[key] = 1.0
		_mark_glb_scales_dirty()
	return float(scales[key])


func _store_selected_glb_scale(value: float) -> void:
	if selected.get_extension().to_lower() != "glb":
		return
	if not glb_scales_error.is_empty():
		_set_status(glb_scales_error, true)
		return
	var scales := _selected_glb_scales()
	var key := _selected_glb_scale_key()
	if key.is_empty():
		return
	scales[key] = value
	_mark_glb_scales_dirty()


func _import_glb_scale(source: String, zip_entry: bool) -> float:
	var library: Dictionary = glb_scales.get(_glb_library_root(), {})
	if library.is_empty():
		return 1.0
	if zip_entry:
		var archive := _glb_relative_path(viewed_folder)
		var archives: Dictionary = library["archives"]
		var entries: Dictionary = archives.get(archive, {})
		return float(entries.get(source, 1.0))
	var scales: Dictionary = library["files"]
	return float(scales.get(_glb_relative_path(source), 1.0))


func _flush_glb_scales() -> void:
	if not glb_scales_dirty or not glb_scales_error.is_empty():
		return
	var directory_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GLB_SCALES_PATH.get_base_dir()))
	if directory_error != OK:
		_set_status("Cannot create Asset Manager data folder: " + error_string(directory_error), true)
		glb_scales_delay = 5.0
		return
	var temp := GLB_SCALES_PATH + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		_set_status("Cannot save GLB scales: " + error_string(FileAccess.get_open_error()), true)
		glb_scales_delay = 5.0
		return
	file.store_string(JSON.stringify({"version": 1, "libraries": glb_scales}, "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(GLB_SCALES_PATH))
	if error != OK:
		_set_status("Cannot save GLB scales: " + error_string(error), true)
		glb_scales_delay = 5.0
		return
	glb_scales_dirty = false


func _update_model_scale_controls() -> void:
	var value := model_scale.x
	model_scale_slider.set_value_no_signal(minf(value, model_scale_slider.max_value))
	model_scale_input.set_value_no_signal(value)


func _change_model_scale(value: float, persist: bool = true) -> void:
	if not is_instance_valid(model_scale_node) or not is_instance_valid(preview_model):
		return
	model_scale = Vector3.ONE * value
	_update_model_scale_controls()
	model_scale_node.scale = model_scale
	model_bounds_size = model_base_bounds_size * model_scale
	model_radius = maxf(model_bounds_size.length() * 0.5, 0.01)
	var vertical_forward := model_forward.selected >= 2
	var depth := model_bounds_size.y if vertical_forward else model_bounds_size.z
	model_half_height = (model_bounds_size.z if vertical_forward else model_bounds_size.y) * 0.5
	model_horizontal_radius = maxf(Vector2(model_bounds_size.x, depth).length() * 0.5, 0.001)
	model_grid.set_bounds(model_bounds_size, model_radius)
	model_statistics.text = "Vertices: %d   Polygons: %d   Faces: %d\nWidth: %s m   Height: %s m   Depth: %s m" % [model_mesh_statistics["vertices"], model_mesh_statistics["triangles"], model_mesh_statistics["triangles"], String.num(model_bounds_size.x, 6), String.num(model_bounds_size.y, 6), String.num(model_bounds_size.z, 6)]
	model_zoom = 1.0
	model_pan = Vector2.ZERO
	_frame_model()
	if is_instance_valid(model_debug):
		model_debug.set_normal_length(_normal_world_length())
	_update_model_save_button()
	_update_info()
	if persist:
		_store_selected_glb_scale(value)


func _model_save_error() -> String:
	if not is_instance_valid(preview_model):
		return "Select a 3D model to save."
	if selected.get_extension().to_lower() != "glb":
		return "Only resized GLB models can be saved."
	if model_scale.is_equal_approx(Vector3.ONE):
		return "Resize the GLB model before saving."
	return ""


func _update_model_save_button() -> void:
	model_save_button.visible = is_instance_valid(preview_model) and selected.get_extension().to_lower() == "glb"
	model_save_button.disabled = not _model_save_error().is_empty()


func _open_model_save_dialog() -> void:
	var error := _model_save_error()
	if not error.is_empty():
		_set_status(error, true)
		return
	var folder := EditorInterface.get_current_directory()
	model_save_dialog.current_dir = folder if folder.begins_with("res://") and DirAccess.dir_exists_absolute(folder) else "res://"
	model_save_dialog.current_file = selected.get_file().get_basename() + "_scaled.glb"
	model_save_dialog.popup_centered_ratio(0.75)


func _export_source_model(source: String, zip_entry: bool) -> Dictionary:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.set_handle_binary_image(GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED)
	var error := OK
	if zip_entry:
		var entry := _read_zip_entry(source)
		if entry.has("error"):
			return {"error": entry["error"]}
		var prepared := _prepare_zip_gltf(entry["data"], "glb", source)
		if prepared.has("error"):
			return {"error": prepared["error"]}
		error = document.append_from_buffer(prepared["data"], "", state)
	else:
		error = document.append_from_file(source, state)
	if error != OK:
		return {"error": "Could not reload the model for export: " + error_string(error)}
	var scene := document.generate_scene(state, 30.0, false, false)
	if scene == null:
		return {"error": "Could not recreate the model for export."}
	var importer_meshes := {}
	_add_importer_meshes(scene, importer_meshes)
	_retarget_export_animations(scene, importer_meshes)
	return {"scene": scene}


func _retarget_export_animations(node: Node, importer_meshes: Dictionary) -> void:
	if node is AnimationPlayer:
		for animation_name in node.get_animation_list():
			_retarget_blend_shapes(node, node.get_animation(animation_name), importer_meshes)
	for child in node.get_children():
		_retarget_export_animations(child, importer_meshes)


func _set_export_owners(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		_set_export_owners(child, root)


func _scaled_glb_data(source: String, zip_entry: bool, scale_factor: float, center_override: Variant = null) -> Dictionary:
	var result := _export_source_model(source, zip_entry)
	if result.has("error"):
		return result
	var scene: Node = result["scene"]
	var center := Vector3.ZERO
	if center_override is Vector3:
		center = center_override
	else:
		var bounds: Array[AABB] = []
		_collect_mesh_bounds(scene, Transform3D.IDENTITY, bounds)
		if bounds.is_empty():
			scene.free()
			return {"error": "The GLB contains no visible meshes: " + source}
		var combined := bounds[0]
		for i in range(1, bounds.size()):
			combined = combined.merge(bounds[i])
		center = combined.get_center()
	var root := Node3D.new()
	root.name = "ScaledModel"
	root.position = center
	var scaled := Node3D.new()
	scaled.name = "Scale"
	scaled.scale = Vector3.ONE * scale_factor
	root.add_child(scaled)
	var offset := Node3D.new()
	offset.name = "Offset"
	offset.position = -center
	scaled.add_child(offset)
	offset.add_child(scene)
	_set_export_owners(root, root)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(root, state)
	var bytes := document.generate_buffer(state) if error == OK else PackedByteArray()
	root.free()
	if error != OK or bytes.is_empty():
		return {"error": "Could not export the scaled GLB: " + (error_string(error) if error != OK else "the exporter returned no data.")}
	return {"data": bytes}


func _save_scaled_model(path: String) -> void:
	var eligibility_error := _model_save_error()
	if not eligibility_error.is_empty():
		_set_status(eligibility_error, true)
		return
	if path.get_extension().to_lower() != "glb" or not _safe_import_destination(path):
		_set_status("Choose a safe .glb path inside the project.", true)
		return
	if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		_set_status("The GLB already exists and was not overwritten: " + path, true)
		return
	var result := _scaled_glb_data(selected, _zip_view_open() and active_list == folder_list, model_scale.x, model_center)
	if result.has("error"):
		_set_status(str(result["error"]), true)
		return
	var bytes: PackedByteArray = result["data"]
	var temporary := path.get_base_dir().path_join(".asset-manager-%d-%d.tmp" % [Time.get_ticks_usec(), randi()])
	if not _safe_import_destination(temporary) or FileAccess.file_exists(temporary) or DirAccess.dir_exists_absolute(temporary):
		_set_status("Cannot create the temporary GLB export file.", true)
		return
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		_set_status("Cannot write the temporary GLB: " + error_string(FileAccess.get_open_error()), true)
		return
	file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	if error == OK:
		if not _safe_import_destination(path) or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			error = ERR_ALREADY_EXISTS
		else:
			error = DirAccess.rename_absolute(temporary, path)
	if error != OK:
		var cleanup_error := DirAccess.remove_absolute(temporary)
		var message := "Could not save the scaled GLB: " + error_string(error)
		if cleanup_error != OK:
			message += "; could not remove temporary file: " + error_string(cleanup_error)
		_set_status(message, true)
		return
	EditorInterface.get_resource_filesystem().scan()
	_set_status("Scaled GLB saved: %s. Godot-specific features and custom shaders may not be retained." % path, false)


func _set_model_grid_units(imperial: bool) -> void:
	model_grid_units.text = "Imperial" if imperial else "Metric"
	model_grid_spacing.text = "1/16 in / 1 in / 1 ft" if imperial else "1 mm / 1 cm / 1 m"
	if is_instance_valid(model_grid):
		model_grid.set_imperial(imperial)


func _set_model_background(color: Color) -> void:
	color.a = 1.0
	model_background.color = color
	if is_instance_valid(model_environment):
		model_environment.background_color = color
	EditorInterface.get_editor_settings().set_project_metadata("asset_manager", "model_background_color", color)


func _update_model_debug(_pressed: bool) -> void:
	if is_instance_valid(model_debug):
		model_debug.free()
		model_debug = null
	if not is_instance_valid(preview_model) or not (model_wireframe.button_pressed or model_normals.button_pressed):
		return
	model_debug = ModelDebug.new()
	model_root.add_child(model_debug)
	model_debug.configure(preview_model, model_wireframe.button_pressed, model_normals.button_pressed, _normal_world_length())
	if not model_debug.errors.is_empty():
		_set_status("3D overlay: " + "; ".join(model_debug.errors), true)


func _normal_world_length() -> float:
	return maxf(model_bounds_size.length() * 0.5, 0.000001) * model_normal_length


func _process(delta: float) -> void:
	if glb_scales_dirty:
		glb_scales_delay -= delta
		if glb_scales_delay <= 0.0:
			_flush_glb_scales()
	_process_thumbnail()
	_process_shader_sample_thumbnail()
	_update_background_index(delta)
	if model_pivot and is_visible_in_tree() and model_container.visible and not model_frozen and not model_dragging and not model_panning:
		model_pivot.rotation.y += delta * 0.4 * model_rotation_speed
		if not is_equal_approx(model_zoom, 1.0):
			_frame_model()
	if player and player.playing and waveform.visible:
		_update_audio_controls()
	if extraction and not extraction.thread.is_alive():
		var library := extraction.library
		var project_destination := extraction.project_destination
		var result: Dictionary = extraction.thread.wait_to_finish()
		extraction = null
		_update_audio_selection()
		if result.has("path"):
			if project_destination:
				EditorInterface.get_resource_filesystem().scan()
			elif library == library_dir:
				_add_extracted_file(result["path"])
			_set_status("Extracted audio: " + str(result["path"]))
		else:
			_set_status(str(result.get("error", "Audio extraction failed.")), true)


func _exit_tree() -> void:
	_flush_glb_scales()
	if index_thread != null:
		index_thread.wait_to_finish()
		index_thread = null
	if extraction:
		extraction.cancel()
		var result: Dictionary = extraction.thread.wait_to_finish()
		if result.has("error") and result["error"] != "Audio extraction was cancelled.":
			push_error(str(result["error"]))
		extraction = null


func _cycle_model_forward() -> void:
	if model_orientation == null:
		_set_status("Select a 3D model to change its forward direction.")
		return
	var index := (model_forward.selected + 1) % MODEL_FORWARD_DIRECTIONS.size()
	model_forward.select(index)
	_set_model_forward(index)


func _set_model_forward(index: int) -> void:
	if model_orientation == null:
		return
	match index:
		0: model_orientation.rotation = Vector3.ZERO
		1: model_orientation.rotation = Vector3(0, PI, 0)
		2: model_orientation.rotation = Vector3(PI / 2.0, 0, 0)
		3: model_orientation.rotation = Vector3(-PI / 2.0, 0, 0)
	model_pivot.rotation = Vector3.ZERO
	var vertical_forward := index >= 2
	var depth := model_bounds_size.y if vertical_forward else model_bounds_size.z
	model_half_height = (model_bounds_size.z if vertical_forward else model_bounds_size.y) * 0.5
	model_horizontal_radius = maxf(Vector2(model_bounds_size.x, depth).length() * 0.5, 0.001)
	_frame_model()


func _frame_model() -> void:
	if model_camera == null or not model_container.visible:
		return
	var viewport_size := model_container.size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var half_vertical := deg_to_rad(model_camera.fov) * 0.5
	var half_horizontal := atan(tan(half_vertical) * viewport_size.x / viewport_size.y)
	var pitch: float = model_pivot.rotation.x
	# Enclose the tilted model for every automatic Y-axis rotation.
	var horizontal_radius := model_horizontal_radius + model_half_height * absf(sin(pitch))
	var half_height := model_half_height * absf(cos(pitch)) + model_horizontal_radius * absf(sin(pitch))
	var horizontal_distance := horizontal_radius / sin(half_horizontal)
	var vertical_distance := horizontal_radius + half_height / tan(half_vertical)
	var frame_distance := maxf(horizontal_distance, vertical_distance) * 1.05
	var basis := model_pivot.basis * model_orientation.basis
	var half_bounds := model_bounds_size * 0.5
	var depth_extent := absf(basis.x.z) * half_bounds.x + absf(basis.y.z) * half_bounds.y + absf(basis.z.z) * half_bounds.z
	var minimum_distance := depth_extent + maxf(model_radius * 0.002, 0.00001)
	var distance := minimum_distance + maxf(frame_distance - minimum_distance, 0.00001) * model_zoom
	model_camera.near = maxf(minf(model_radius / 1000.0, (distance - depth_extent) * 0.1), 0.000001)
	model_camera.far = maxf(model_radius * 100.0, maxf(distance + model_radius * 3.0, 100.0))
	var target := model_center + Vector3(model_pan.x, model_pan.y, 0)
	model_camera.position = target + Vector3(0, 0, distance)
	model_camera.look_at(target)


func _font_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed:
			_zoom_font(event.factor if event.button_index == MOUSE_BUTTON_WHEEL_UP else -event.factor)
		font_sample.accept_event()


func _zoom_font(steps: float) -> void:
	var size := font_sample.get_theme_font_size("font_size")
	font_sample.add_theme_font_size_override("font_size", roundi(clampf(size * pow(1.1, steps), 8.0, 256.0)))


func _zoom_preview(steps: float) -> void:
	if font_sample.is_visible_in_tree():
		_zoom_font(steps)
	elif waveform.is_visible_in_tree():
		waveform.zoom_by(pow(2.0, steps))
	else:
		_zoom_model(-steps)


func _model_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					model_dragging = true
					model_panning = false
					model_drag_distance = 0.0
				elif model_dragging:
					model_dragging = false
					if model_drag_distance < 4.0 * EditorInterface.get_editor_scale():
						_toggle_model_freeze()
				model_container.accept_event()
			MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					model_panning = true
					model_dragging = false
				else:
					model_panning = false
				model_container.accept_event()
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					_toggle_model_freeze()
				model_container.accept_event()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom_model(-event.factor if event.button_index == MOUSE_BUTTON_WHEEL_UP else event.factor)
				model_container.accept_event()
	elif event is InputEventMouseMotion and (model_dragging or model_panning):
		if model_panning:
			_pan_model(event.relative)
		else:
			model_drag_distance += event.relative.length()
			_rotate_model(event.relative)
		model_container.accept_event()


func _pan_model(relative: Vector2) -> void:
	if model_camera == null or model_container.size.y <= 0.0:
		return
	var distance := absf(model_camera.position.z - model_center.z)
	var units_per_pixel := 2.0 * distance * tan(deg_to_rad(model_camera.fov) * 0.5) / model_container.size.y
	model_pan += Vector2(-relative.x, relative.y) * units_per_pixel
	_frame_model()


func _rotate_model(relative: Vector2) -> void:
	if model_pivot == null:
		_set_status("Select a 3D model to rotate.")
		return
	model_pivot.rotation.y += relative.x * 0.01
	model_pivot.rotation.x = clampf(model_pivot.rotation.x + relative.y * 0.01, -PI / 2.0 + 0.01, PI / 2.0 - 0.01)
	_frame_model()


func _zoom_model(steps: float) -> void:
	if model_camera == null:
		_set_status("Select a 3D model to zoom.")
		return
	model_zoom = clampf(model_zoom * pow(1.0 - model_zoom_influence, -steps), MODEL_MIN_ZOOM, 10.0)
	_frame_model()


func _reset_model_transform() -> void:
	if model_pivot == null:
		_set_status("Select a 3D model to reset.")
		return
	model_pivot.rotation = Vector3.ZERO
	model_zoom = 1.0
	model_pan = Vector2.ZERO
	model_camera.fov = MODEL_PREVIEW_FOV
	_frame_model()


func _toggle_model_freeze() -> void:
	if model_pivot == null:
		_set_status("Select a 3D model to freeze the preview.")
		return
	model_frozen = not model_frozen
	if model_frozen:
		frozen_animation_players.clear()
		for animation_player in model_animation_players:
			if animation_player.is_playing():
				animation_player.pause()
				frozen_animation_players.append(animation_player)
	else:
		for animation_player in frozen_animation_players:
			if is_instance_valid(animation_player):
				if animation_index >= 0 and animation_index < model_animations.size() and model_animations[animation_index]["player"] == animation_player:
					animation_player.play("", -1.0, model_animation_speed)
				else:
					animation_player.play()
		frozen_animation_players.clear()
	model_container.tooltip_text = "Left-drag to rotate, middle-drag to pan, scroll to zoom, click or right-click to %s" % ("resume" if model_frozen else "freeze")


func _collect_animations(node: Node, importer_meshes: Dictionary, include_reset: bool) -> void:
	if node is AnimationPlayer:
		model_animation_players.append(node)
		var names: PackedStringArray = node.get_animation_list()
		for name in names:
			if include_reset or name != "RESET":
				_retarget_blend_shapes(node, node.get_animation(name), importer_meshes)
				model_animations.append({"player": node, "name": name})
		node.animation_finished.connect(_animation_finished.bind(node))
	for child in node.get_children():
		_collect_animations(child, importer_meshes, include_reset)


func _retarget_blend_shapes(animation_player: AnimationPlayer, animation: Animation, importer_meshes: Dictionary) -> void:
	var root := animation_player.get_node_or_null(animation_player.root_node)
	if root == null:
		_set_status("Cannot resolve animation root for " + str(animation_player.get_path()), true)
		return
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_BLEND_SHAPE:
			continue
		var path := animation.track_get_path(track)
		var target := root.get_node_or_null(NodePath(path.get_concatenated_names()))
		if target != null and importer_meshes.has(target):
			var mesh: MeshInstance3D = importer_meshes[target]
			var mesh_path := root.get_path_to(mesh)
			animation.track_set_path(track, NodePath(str(mesh_path) + ":" + str(path.get_concatenated_subnames())))


func _cycle_animation(direction: int) -> void:
	if model_animations.is_empty():
		_set_status("This 3D model has no animations.")
		return
	for entry in model_animations:
		var player_node: AnimationPlayer = entry["player"]
		player_node.stop()
		frozen_animation_players.erase(player_node)
	animation_index = posmod(animation_index + direction, model_animations.size())
	var entry := model_animations[animation_index]
	var animation_player: AnimationPlayer = entry["player"]
	var animation_name: String = entry["name"]
	animation_player.play(animation_name, -1.0, model_animation_speed)
	if model_frozen:
		animation_player.advance(0.0)
		animation_player.pause()
		frozen_animation_players.append(animation_player)
	animation_label.text = "%d / %d: %s" % [animation_index + 1, model_animations.size(), animation_name]
	animation_label.tooltip_text = animation_label.text


func _animation_finished(name: StringName, animation_player: AnimationPlayer) -> void:
	if not model_frozen and animation_index >= 0 and animation_index < model_animations.size():
		var entry := model_animations[animation_index]
		if entry["player"] == animation_player and entry["name"] == name:
			animation_player.play(name, -1.0, model_animation_speed)


func _update_animation_speed() -> void:
	if animation_index < 0 or animation_index >= model_animations.size():
		return
	var entry := model_animations[animation_index]
	var animation_player: AnimationPlayer = entry["player"]
	if is_instance_valid(animation_player) and animation_player.is_playing():
		animation_player.play(entry["name"], 0.0, model_animation_speed)


func _add_importer_meshes(node: Node, importer_meshes: Dictionary) -> void:
	for child in node.get_children():
		_add_importer_meshes(child, importer_meshes)
	if node is ImporterMeshInstance3D and node.mesh:
		var instance := MeshInstance3D.new()
		instance.name = "AssetMesh"
		instance.mesh = node.mesh.get_mesh()
		instance.skin = node.skin
		if not node.skeleton_path.is_empty():
			instance.skeleton = NodePath("../" + str(node.skeleton_path))
		node.add_child(instance, true)
		importer_meshes[node] = instance


func _collect_mesh_bounds(node: Node, parent_transform: Transform3D, bounds: Array[AABB], visible_only: bool = false) -> void:
	var transform := parent_transform
	if node is Node3D:
		if visible_only and not node.visible:
			return
		transform = parent_transform * node.transform
	if node is MeshInstance3D and node.mesh:
		var skinned_bounds := _skinned_mesh_bounds(node, transform, visible_only)
		if skinned_bounds.is_empty():
			if not visible_only:
				bounds.append(transform * node.get_aabb())
		else:
			bounds.append(skinned_bounds[0])
	for child in node.get_children():
		_collect_mesh_bounds(child, transform, bounds, visible_only)


func _surface_visible_for_character(instance: MeshInstance3D, surface: int) -> bool:
	if instance.transparency >= 1.0:
		return false
	var material := instance.get_active_material(surface) as BaseMaterial3D
	return material == null or material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED or material.albedo_color.a > 0.0 or material.blend_mode != BaseMaterial3D.BLEND_MODE_MIX or material.next_pass != null


func _skinned_mesh_bounds(instance: MeshInstance3D, transform: Transform3D, visible_only: bool = false) -> Array[AABB]:
	if instance.skin == null and not visible_only:
		return []
	var bone_transforms: Array[Transform3D] = []
	if instance.skin != null:
		var skeleton := instance.get_node_or_null(instance.skeleton) as Skeleton3D
		if skeleton == null:
			_set_status("Cannot resolve the preview mesh's skeleton; framing uses its undeformed bounds.", true)
			return []
		skeleton.force_update_all_bone_transforms()
		for bind in instance.skin.get_bind_count():
			var bone := instance.skin.get_bind_bone(bind)
			var bone_name := instance.skin.get_bind_name(bind)
			if not bone_name.is_empty():
				bone = skeleton.find_bone(bone_name)
			if bone < 0 or bone >= skeleton.get_bone_count():
				_set_status("Cannot resolve a preview skin bone; framing uses undeformed bounds.", true)
				return []
			bone_transforms.append(skeleton.get_bone_global_pose(bone) * instance.skin.get_bind_pose(bind))
	var result: Array[AABB] = []
	for surface in instance.mesh.get_surface_count():
		if visible_only and not _surface_visible_for_character(instance, surface):
			continue
		var arrays := instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		if visible_only and instance.mesh is ArrayMesh and instance.get_blend_shape_count() > 0:
			var shapes: Array = instance.mesh.surface_get_blend_shape_arrays(surface)
			if shapes.size() != instance.get_blend_shape_count():
				_set_status("Cannot determine the preview mesh's blend shape bounds.", true)
				return []
			var base := vertices.duplicate()
			for shape_index in shapes.size():
				var weight := instance.get_blend_shape_value(shape_index)
				if weight == 0.0:
					continue
				var shape_vertices: PackedVector3Array = shapes[shape_index][Mesh.ARRAY_VERTEX]
				if shape_vertices.size() != vertices.size():
					_set_status("Cannot determine the preview mesh's blend shape bounds.", true)
					return []
				for index in vertices.size():
					var delta := shape_vertices[index]
					if instance.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
						delta -= base[index]
					vertices[index] += delta * weight
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		if instance.skin == null or (bones.is_empty() and weights.is_empty()):
			for vertex in vertices:
				var point := transform * vertex
				if result.is_empty():
					result.append(AABB(point, Vector3.ZERO))
				else:
					result[0] = result[0].expand(point)
			continue
		var stride := bones.size() / vertices.size()
		if stride not in [4, 8] or bones.size() != vertices.size() * stride or weights.size() != bones.size():
			_set_status("Invalid preview skin weights; framing uses undeformed bounds.", true)
			return []
		for i in vertices.size():
			var point := Vector3.ZERO
			for influence in stride:
				var index := i * stride + influence
				if weights[index] == 0.0:
					continue
				var bind := bones[index]
				if bind < 0 or bind >= bone_transforms.size():
					_set_status("Invalid preview skin index; framing uses undeformed bounds.", true)
					return []
				point += (bone_transforms[bind] * vertices[i]) * weights[index]
			point = transform * point
			if result.is_empty():
				result.append(AABB(point, Vector3.ZERO))
			else:
				result[0] = result[0].expand(point)
	return result


func _queue_preview(resource: Resource) -> void:
	preview_message.text = "Generating preview..."
	EditorInterface.get_resource_previewer().queue_edited_resource_preview(resource, self, "_preview_ready", preview_serial)


func _preview_ready(_path: String, texture: Texture2D, _thumbnail: Texture2D, serial: int) -> void:
	if serial != preview_serial:
		return
	if texture:
		_show_texture(texture)
	else:
		preview_message.text = "Godot has no visual preview for this resource."


func _toggle_playback() -> void:
	if player.has_stream_playback():
		_stop_audio()
	elif player.stream:
		player.stream_paused = false
		player.play()
		_update_audio_controls()
	else:
		_set_status("Select an audio file to play.")


func _toggle_audio_pause() -> void:
	if player.stream == null:
		_set_status("Select an audio file to play.")
		return
	if player.stream_paused and player.has_stream_playback():
		if audio_paused_seek:
			player.stop()
			player.play(audio_paused_position)
			audio_paused_seek = false
		else:
			player.stream_paused = false
	elif player.playing:
		audio_paused_position = player.get_playback_position()
		player.stream_paused = true
	else:
		player.stream_paused = false
		player.play()
	_update_audio_controls()


func _stop_audio() -> void:
	player.stop()
	player.stream_paused = false
	audio_paused_position = 0.0
	audio_paused_seek = false
	_update_audio_controls()


func _update_audio_controls() -> void:
	var position := audio_paused_position if player.stream_paused else (player.get_playback_position() if player.playing else 0.0)
	var duration := player.stream.get_length() if player.stream else 0.0
	audio_button.text = "Pause" if player.playing and not player.stream_paused else "Play"
	audio_stop.disabled = not player.has_stream_playback()
	audio_time.text = "%s / %s" % [_format_audio_time(position), _format_audio_time(duration)]
	waveform.set_playback_position(position)


func _update_waveform_scroll() -> void:
	audio_scroll.visible = waveform.duration > 0.0 and waveform.zoom > 1.0
	audio_scroll.set_block_signals(true)
	audio_scroll.min_value = 0.0
	audio_scroll.max_value = waveform.duration
	audio_scroll.page = waveform.duration / waveform.zoom
	audio_scroll.set_value_no_signal(waveform.view_start)
	audio_scroll.set_block_signals(false)


func _pan_waveform(direction: float) -> void:
	if not waveform.is_visible_in_tree() or waveform.duration <= 0.0:
		_set_status("Select an audio file with a known duration to navigate its waveform.")
		return
	waveform.set_view_start(waveform.view_start + direction * waveform.duration / waveform.zoom * 0.75)


func _update_audio_selection() -> void:
	if audio_extract_button == null:
		return
	var length := waveform.selection_end - waveform.selection_start
	audio_selection_label.text = "%.3f - %.3f s" % [waveform.selection_start, waveform.selection_end] if length > 0.0 else "Whole file"
	var supported := player.stream is AudioStreamWAV or player.stream is AudioStreamOggVorbis or player.stream is AudioStreamMP3
	var available_length := length if length > 0.0 else waveform.duration
	audio_extract_button.disabled = extraction != null or not supported or not is_finite(available_length) or available_length * AudioServer.get_mix_rate() < 1.0


func _extract_audio(to_project: bool = false) -> void:
	if extraction:
		_set_status("An audio extraction is already in progress.")
		return
	if not waveform.is_visible_in_tree() or not (player.stream is AudioStreamWAV or player.stream is AudioStreamOggVorbis or player.stream is AudioStreamMP3):
		_set_status("Select a WAV, OGG, or MP3 audio file to extract.", true)
		return
	var rate := int(AudioServer.get_mix_rate())
	var start := waveform.selection_start
	var end := waveform.selection_end
	if end <= start:
		start = 0.0
		end = waveform.duration
	if not is_finite(end) or (end - start) * rate < 1.0:
		_set_status("Audio duration is too short or unavailable to extract.", true)
		return
	var output_dir := ""
	if to_project:
		output_dir = EditorInterface.get_current_directory()
		if not output_dir.begins_with("res://") or not DirAccess.dir_exists_absolute(output_dir):
			_set_status("Select a valid project folder in the FileSystem dock.", true)
			return
	else:
		var root := DirAccess.open(library_dir)
		if root == null:
			_set_status("Cannot access the library directory: " + library_dir, true)
			return
		if root.is_link("extracted"):
			_set_status("The library's extracted folder cannot be a symbolic link.", true)
			return
		if not root.dir_exists("extracted"):
			var error := root.make_dir("extracted")
			if error != OK:
				_set_status("Cannot create the extracted folder: " + error_string(error), true)
				return
		output_dir = library_dir.path_join("extracted")
	var filename := "%s_extract_%d_%d.wav" % [selected.get_file().get_basename().substr(0, 100), Time.get_ticks_usec(), randi()]
	var output := output_dir.path_join(filename)
	if to_project and not _safe_import_destination(output):
		_set_status("Cannot extract to an unsafe project destination: " + output, true)
		return
	extraction = AudioExtract.new()
	extraction.library = library_dir
	extraction.project_destination = to_project
	var error := extraction.thread.start(extraction.extract.bind(AudioWaveform.unlooped_stream(player.stream), start, end, rate, ProjectSettings.globalize_path(output) if to_project else output))
	if error != OK:
		extraction = null
		_set_status("Could not start audio extraction: " + error_string(error), true)
	else:
		_set_status("Extracting audio to " + output)
	_update_audio_selection()


func _add_extracted_file(path: String) -> void:
	index_epoch += 1
	if category in ["ZIP", "Blacklisted"]:
		return
	var entry := path.get_base_dir() if category == "Folders" else path
	if entry not in files:
		files.append(entry)
		files.sort()
		_populate()
	if folder_list.visible:
		var folder_prefix := viewed_folder.simplify_path().replace("\\", "/").trim_suffix("/") + "/"
		if path.simplify_path().replace("\\", "/").begins_with(folder_prefix) and path not in folder_files:
			folder_files.append(path)
			folder_files.sort()
			_populate_folder_files()


func _library_folder_for_project_file(path: String) -> String:
	var kind := _category_for(path)
	if kind == "Resources":
		var native := _native_categories(path)
		for candidate in ["Materials", "Particles", "Animations", "Tiles", "Physics", "Navigation", "Environment", "Images", "Sound", "Font", "3D", "2D", "Shaders"]:
			if candidate in native:
				kind = candidate
				break
	return _category_label(kind)


func _copy_project_files_to_library(paths: Array) -> Dictionary:
	var copied: Array[String] = []
	var indexed: Array[String] = []
	var problems: Array[String] = []
	var dependency_warning := false
	var refresh_project := false
	var root := DirAccess.open(library_dir) if not library_dir.is_empty() else null
	if root == null:
		problems.append("Choose an accessible library in Asset Manager first.")
	elif paths.is_empty():
		problems.append("Select project files in the FileSystem dock.")
	else:
		for value in paths:
			if not value is String:
				problems.append("The selection contains an invalid project path.")
				continue
			var source: String = value
			if not _safe_import_destination(source) or not FileAccess.file_exists(source) or DirAccess.dir_exists_absolute(source):
				problems.append("%s: not a readable project file, or its path contains a symbolic link." % source)
				continue
			var absolute := ProjectSettings.globalize_path(source)
			var folder := _library_folder_for_project_file(absolute)
			if root.is_link(folder):
				problems.append("%s: library folder is a symbolic link." % folder)
				continue
			if not root.dir_exists(folder):
				var mkdir_error := root.make_dir(folder)
				if mkdir_error != OK:
					problems.append("%s: cannot create library folder: %s." % [folder, error_string(mkdir_error)])
					continue
			if root.is_link(folder):
				problems.append("%s: library folder is a symbolic link." % folder)
				continue
			var output_dir := library_dir.path_join(folder)
			var destination := DirAccess.open(output_dir)
			if destination == null:
				problems.append("%s: cannot access library folder." % output_dir)
				continue
			if source.get_extension().to_lower() in SCENES:
				var bundle := SceneBundle.export_scene(source, output_dir)
				if bundle.has("error"):
					problems.append(str(bundle["error"]))
					continue
				copied.append(bundle["scene"])
				for bundled_file in bundle["files"]:
					if not str(bundled_file).get_file().begins_with("."):
						indexed.append(bundled_file)
				for warning in bundle.get("warnings", []):
					problems.append(str(warning))
				if ProjectSettings.localize_path(bundle["scene"]).begins_with("res://"):
					refresh_project = true
				continue
			var name := source.get_file()
			var target := output_dir.path_join(name)
			if destination.is_link(name) or FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
				problems.append("%s: already exists in the library; not overwritten." % target)
				continue
			var temporary_name := ".asset-manager-%d-%d.tmp" % [Time.get_ticks_usec(), randi()]
			var temporary := output_dir.path_join(temporary_name)
			if destination.is_link(temporary_name) or FileAccess.file_exists(temporary) or DirAccess.dir_exists_absolute(temporary):
				problems.append("%s: temporary file already exists." % temporary)
				continue
			var error := DirAccess.copy_absolute(absolute, temporary)
			if error == OK:
				if destination.is_link(name) or FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
					error = ERR_ALREADY_EXISTS
				else:
					error = DirAccess.rename_absolute(temporary, target)
			if error != OK:
				problems.append("%s: could not copy to library: %s." % [source, error_string(error)])
				if FileAccess.file_exists(temporary):
					var cleanup_error := DirAccess.remove_absolute(temporary)
					if cleanup_error != OK:
						problems.append("%s: could not remove temporary file: %s." % [temporary, error_string(cleanup_error)])
				continue
			copied.append(target)
			indexed.append(target)
			if source.get_extension().to_lower() in ["gltf", "glb", "obj", "fbx", "blend", "dae", "tres", "res", "material", "anim", "mesh", "gdextension"]:
				dependency_warning = true
			if ProjectSettings.localize_path(target).begins_with("res://"):
				refresh_project = true
	if not copied.is_empty():
		_index_added_library_files(indexed)
		if refresh_project:
			EditorInterface.get_resource_filesystem().scan()
	var message := "Added %d file%s to the library." % [copied.size(), "" if copied.size() == 1 else "s"]
	if not copied.is_empty():
		message += "\n\n" + "\n".join(copied)
	if dependency_warning:
		message += "\n\nOnly selected files were copied. Referenced dependencies are not copied or remapped."
	if not problems.is_empty():
		message += "\n\n" + "\n".join(problems)
	_set_status(message, not problems.is_empty())
	return {"message": message, "copied": copied, "problems": problems}


func _index_added_library_files(paths: Array[String]) -> void:
	index_epoch += 1
	var changed := false
	var folder_changed := false
	var folder_prefix := viewed_folder.simplify_path().replace("\\", "/").trim_suffix("/") + "/"
	for path in paths:
		var entry := path
		if category == "Folders":
			var relative := path.replace("\\", "/").trim_prefix(library_dir.replace("\\", "/").trim_suffix("/") + "/")
			entry = library_dir.path_join(relative.get_slice("/", 0))
		if entry not in files:
			files.append(entry)
			changed = true
		if category == "Folders" and folder_list.visible and path.simplify_path().replace("\\", "/").begins_with(folder_prefix) and path not in folder_files:
			folder_files.append(path)
			folder_changed = true
	if changed:
		files.sort()
		_populate()
	if folder_changed:
		folder_files.sort()
		_populate_folder_files()


func _format_audio_time(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	return "%d:%02d" % [whole / 60, whole % 60]


func _seek_audio(position: float) -> void:
	if player.stream == null or player.stream.get_length() <= 0.0:
		_set_status("Select an audio file with a known duration to seek.")
		return
	var target := clampf(position, 0.0, maxf(0.0, player.stream.get_length() - 0.001))
	if player.stream_paused and player.has_stream_playback():
		audio_paused_position = target
		audio_paused_seek = true
	elif player.playing:
		player.seek(target)
	else:
		player.stream_paused = false
		player.play(target)
	_update_audio_controls()


func _seek_audio_relative(seconds: float) -> void:
	var position := audio_paused_position if player.stream_paused else (player.get_playback_position() if player.playing else 0.0)
	_seek_audio(position + seconds)


func _copy_to_current_directory() -> void:
	_copy_to(EditorInterface.get_current_directory())


func _copy_to(destination: String) -> void:
	var paths: Array[String] = []
	for index in active_list.get_selected_items():
		paths.append(active_list.get_item_metadata(index))
	_copy_files(paths, destination)


func _choose_destination() -> void:
	if _active_category() == "Folders":
		_set_status("Folder copying is not supported. Select files instead.", true)
		return
	destination_category = _active_category()
	var current := _category_destination(destination_category)
	destination_dialog.current_dir = current if not current.is_empty() else "res://"
	destination_dialog.popup_centered_ratio(0.75)


func _category_destination(name: String) -> String:
	var settings := EditorInterface.get_editor_settings()
	var destination := str(settings.get_project_metadata("asset_manager", "destination_" + name.to_lower(), MISSING_DESTINATION))
	if destination == MISSING_DESTINATION and name in ["2D", "Video", "Scenes", "Materials", "Particles", "Animations", "Tiles", "Physics", "Navigation", "Environment", "Scripts", "Shaders", "Resources", "ZIP"]:
		destination = str(settings.get_project_metadata("asset_manager", "destination_other", ""))
	return "" if destination == MISSING_DESTINATION else destination


func _set_category_destination(path: String) -> void:
	var destination := path.simplify_path()
	if not destination.begins_with("res://") or not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(destination)):
		_set_status("Choose an existing folder inside the project.", true)
		return
	var name := destination_category if not destination_category.is_empty() else _active_category()
	EditorInterface.get_editor_settings().set_project_metadata("asset_manager", "destination_" + name.to_lower(), destination)
	destination_category = ""
	_set_status("%s destination set to %s" % [_category_label(name), destination])


func _copy_to_category() -> void:
	_copy_to(_category_destination(_active_category()))


func _copy_all_to_category() -> void:
	if _zip_view_open() and active_list == folder_list:
		_set_status("Select ZIP entries explicitly before importing them.", true)
		return
	var paths: Array[String] = []
	for index in active_list.item_count:
		paths.append(active_list.get_item_metadata(index))
	_copy_files(paths, _category_destination(_active_category()))


func _copy_files(paths: Array[String], destination: String) -> void:
	if _active_category() == "Folders":
		_set_status("Folder copying is not supported. Select files instead.", true)
		return
	if paths.is_empty():
		_set_status("No files to copy. Select files or use Copy all shown.", true)
		return
	var folder := destination.simplify_path()
	if not folder.begins_with("res://") or not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(folder)):
		_set_status("Choose an existing project destination folder first.", true)
		return
	var zip_entries := _zip_view_open() and active_list == folder_list
	var plan: Array[Dictionary] = []
	var problems: Array[String] = []
	var occupied: Dictionary = {}
	var replacements := 0
	for source in paths:
		if source.get_extension().to_lower() == "glb" and not glb_scales_error.is_empty():
			problems.append(glb_scales_error)
			continue
		var group := _import_group(source, zip_entries)
		if group.has("error"):
			problems.append(str(group["error"]))
			continue
		var items: Array = group["items"]
		if not items.is_empty() and items[0].has("warning"):
			problems.append(items[0]["warning"])
		var prefix := ""
		var suffix := 1
		var reusable: Dictionary = {}
		while true:
			reusable.clear()
			var conflict := false
			var invalid := ""
			for item in items:
				var relative: String = item["relative"]
				var output_path := folder.path_join(prefix.path_join(relative) if not prefix.is_empty() else relative)
				if not _safe_import_destination(output_path):
					invalid = "Unsafe destination (symbolic link or invalid path): " + output_path
					break
				var target := ProjectSettings.globalize_path(output_path)
				var key := target.to_lower() if OS.get_name() in ["Windows", "macOS"] else target
				var source_key := str(item["source"]).simplify_path()
				if OS.get_name() in ["Windows", "macOS"]:
					source_key = source_key.to_lower()
				if not zip_entries and key == source_key:
					invalid = "Source and destination are the same file: " + target
					break
				if DirAccess.dir_exists_absolute(target) or (occupied.has(key) and occupied[key] != item["source"]):
					if import_policy.selected == ImportPolicy.REPLACE:
						invalid = "Destination conflicts with a directory or another selected file: " + target
						break
					conflict = true
					break
				if FileAccess.file_exists(target) and not occupied.has(key):
					if item["source"] != source and not group.has("bundle_groups") and _same_import_content(str(item["source"]), target, zip_entries):
						reusable[key] = true
						continue
					conflict = true
					if import_policy.selected != ImportPolicy.REPLACE:
						break
			if not invalid.is_empty():
				problems.append(invalid)
				items = []
				break
			if not conflict:
				break
			if import_policy.selected == ImportPolicy.SKIP:
				problems.append("%s: already exists or conflicts; not overwritten" % source)
				items = []
				break
			if import_policy.selected == ImportPolicy.REPLACE:
				break
			suffix += 1
			if items.size() == 1:
				var original := source.get_file()
				var ext := original.get_extension()
				items[0]["relative"] = original.get_basename() + "_%d" % suffix + ("." + ext if not ext.is_empty() else "")
			else:
				prefix = source.get_file().get_basename().validate_filename() + "_%d" % suffix
		var required: Array[String] = []
		if items.size() > 1:
			for item in items:
				if item["source"] != source:
					var relative: String = item["relative"]
					required.append(ProjectSettings.globalize_path(folder.path_join(prefix.path_join(relative) if not prefix.is_empty() else relative)))
		for item in items:
			var relative: String = item["relative"]
			var target := ProjectSettings.globalize_path(folder.path_join(prefix.path_join(relative) if not prefix.is_empty() else relative))
			var key := target.to_lower() if OS.get_name() in ["Windows", "macOS"] else target
			if occupied.has(key):
				if occupied[key] != item["source"]:
					problems.append("%s: conflicts with another selected file" % target)
				continue
			if reusable.has(key):
				occupied[key] = item["source"]
				continue
			if DirAccess.dir_exists_absolute(target):
				problems.append("%s: destination is a directory" % target)
				continue
			if FileAccess.file_exists(target):
				replacements += 1
			occupied[key] = item["source"]
			var primary: bool = item["source"] == source
			var scale_factor := _import_glb_scale(source, zip_entries) if primary and source.get_extension().to_lower() == "glb" else 1.0
			var center: Variant = model_center if primary and source == selected and is_instance_valid(preview_model) else null
			var remaps: Dictionary = {}
			if group.has("bundle_groups"):
				var mapping: Dictionary = group["bundle_groups"][item["owner"]]
				for original in mapping:
					var bundle_relative: String = group["bundle_name"].path_join(mapping[original])
					remaps[original] = folder.path_join(prefix.path_join(bundle_relative) if not prefix.is_empty() else bundle_relative)
			plan.append({"source": item["source"], "target": target, "primary": primary, "replace": FileAccess.file_exists(target), "requires": required if primary else [], "scale": scale_factor, "center": center, "bundle_remaps": remaps})
	var job := {"plan": plan, "problems": problems, "zip": zip_entries, "archive": viewed_folder, "destination": folder, "requested": paths.size(), "policy": import_policy.selected}
	if replacements > 0 and import_policy.selected == ImportPolicy.REPLACE:
		pending_import = job
		replace_files.clear()
		for item in plan:
			if item["replace"]:
				replace_files.add_item(ProjectSettings.localize_path(item["target"]))
				replace_files.set_item_tooltip(replace_files.item_count - 1, str(item["target"]))
		replace_dialog.popup_centered(Vector2i(500, 240) * EditorInterface.get_editor_scale())
	else:
		_execute_import(job)


func _safe_import_destination(path: String) -> bool:
	if not path.begins_with("res://"):
		return false
	var relative := path.trim_prefix("res://")
	if not _safe_zip_entry(relative):
		return false
	var directory := DirAccess.open("res://")
	if directory == null:
		return false
	var components := relative.split("/")
	for index in components.size():
		if directory.is_link(components[index]):
			return false
		if index < components.size() - 1 and directory.change_dir(components[index]) != OK:
			return not DirAccess.dir_exists_absolute(directory.get_current_dir().path_join(components[index])) and not FileAccess.file_exists(directory.get_current_dir().path_join(components[index]))
	return true


func _same_import_content(source: String, target: String, zip_entries: bool) -> bool:
	var target_hash := FileAccess.get_sha256(target)
	if target_hash.is_empty():
		return false
	if not zip_entries:
		return FileAccess.get_sha256(source) == target_hash
	var result := _read_zip_entry(source)
	if result.has("error"):
		return false
	var hashing := HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(result["data"]) != OK:
		return false
	return hashing.finish().hex_encode() == target_hash


func _scene_bundle_import_group(source: String) -> Dictionary:
	if library_dir.is_empty():
		return {}
	var root := source.get_base_dir()
	var library_root := _glb_library_root()
	root = ProjectSettings.globalize_path(root).simplify_path().replace("\\", "/")
	var library_prefix := library_root.trim_suffix("/") + "/"
	if library_root.is_empty() or not root.begins_with(library_prefix) or root == library_root:
		return {}
	while root != library_root and root.begins_with(library_prefix) and not FileAccess.file_exists(root.path_join(".asset_manager_bundle.json")):
		root = root.get_base_dir()
	if root == library_root:
		return {}
	var manifest_path := root.path_join(".asset_manager_bundle.json")
	var root_relative := root.trim_prefix(library_prefix)
	if not _safe_library_file(library_dir, root_relative.path_join(".asset_manager_bundle.json")):
		return {"error": "Unsafe scene bundle manifest: " + manifest_path}
	var manifest := JSON.new()
	var file := FileAccess.open(manifest_path, FileAccess.READ)
	if file == null:
		return {"error": "Cannot read scene bundle manifest: " + manifest_path}
	var error := manifest.parse(file.get_as_text())
	if error != OK or not manifest.data is Dictionary or manifest.data.get("version") != 2 or not manifest.data.get("scene") is String or not manifest.data.get("groups") is Dictionary:
		return {"error": "Invalid scene bundle manifest: " + manifest_path}
	var scene_relative: String = manifest.data["scene"]
	if not _safe_zip_entry(scene_relative):
		return {"error": "Invalid scene path in bundle manifest: " + source}
	var selected_relative := ProjectSettings.globalize_path(source).simplify_path().replace("\\", "/").trim_prefix(root + "/")
	var bundle_name := root.get_file()
	if not _safe_zip_entry(bundle_name):
		return {"error": "Unsafe scene bundle folder: " + root}
	var groups: Dictionary = manifest.data["groups"]
	var seen: Dictionary = {}
	var items: Array[Dictionary] = []
	var scene_found := false
	var selected_found := false
	for owner in groups:
		if not owner is String or not owner.begins_with("res://") or not _safe_zip_entry(owner.trim_prefix("res://")) or not groups[owner] is Dictionary:
			return {"error": "Invalid scene bundle group: " + manifest_path}
		var paths: Dictionary = groups[owner]
		if not paths.has(owner):
			return {"error": "Scene bundle group is missing its scene: " + owner}
		for original in paths:
			if not original is String or not original.begins_with("res://") or not _safe_zip_entry(original.trim_prefix("res://")) or not paths[original] is String:
				return {"error": "Invalid scene bundle dependency mapping: " + manifest_path}
			var relative: String = paths[original]
			if not _safe_zip_entry(relative) or not _safe_library_file(library_dir, root_relative.path_join(relative)):
				return {"error": "Missing or unsafe scene bundle file: " + relative}
			if original.get_extension().to_lower() == "tscn" and original != owner:
				continue
			if seen.has(relative.to_lower()):
				return {"error": "Duplicate scene bundle file: " + relative}
			seen[relative.to_lower()] = true
			var bundle_file := source if relative == selected_relative else root.path_join(relative)
			var item := {"source": bundle_file, "relative": bundle_name.path_join(relative), "owner": owner}
			if relative == selected_relative:
				items.push_front(item)
				selected_found = true
			else:
				items.append(item)
			if relative == scene_relative:
				scene_found = true
	if not scene_found or not selected_found:
		return {"error": "The scene bundle manifest is missing a scene: " + source}
	return {"items": items, "bundle_groups": groups, "bundle_name": bundle_name}


func _validate_library_drag(source: String) -> String:
	if source.get_extension().to_lower() in SCENES:
		var bundle := _scene_bundle_import_group(source)
		if bundle.has("error"):
			return str(bundle["error"])
		if not bundle.is_empty():
			return "Bundled scenes must use a copy action so their dependencies can be imported."
	return ""


func _import_group(source: String, zip_entries: bool) -> Dictionary:
	var single := [{"source": source, "relative": source.get_file()}]
	if zip_entries and source not in folder_files:
		return {"error": source + ": entry is not in the open ZIP archive"}
	if not zip_entries and source.get_extension().to_lower() in SCENES:
		var bundle := _scene_bundle_import_group(source)
		if not bundle.is_empty():
			return bundle
	if source.get_extension().to_lower() == "obj":
		return _obj_import_group(source, zip_entries)
	if source.get_extension().to_lower() not in ["gltf", "glb"]:
		if source.get_extension().to_lower() in ["fbx", "blend", "dae", "tres", "res", "tscn", "scn", "material", "anim", "mesh"]:
			single[0]["warning"] = "Dependencies are not discovered automatically for " + source.get_extension().to_upper() + ": " + source
		return {"items": single}
	var data: PackedByteArray
	if zip_entries:
		var result := _read_zip_entry(source)
		if result.has("error"):
			return result
		data = result["data"]
	else:
		if not FileAccess.file_exists(source):
			return {"error": "Missing model: " + source}
		data = FileAccess.get_file_as_bytes(source)
	if source.get_extension().to_lower() == "glb":
		if data.size() < 20 or data.decode_u32(0) != 0x46546c67 or data.decode_u32(4) != 2 or data.decode_u32(16) != 0x4e4f534a or data.decode_u32(12) > data.size() - 20:
			return {"error": "Invalid GLB: " + source}
		data = data.slice(20, 20 + data.decode_u32(12))
	var parsed: Variant = JSON.parse_string(data.get_string_from_utf8())
	if not parsed is Dictionary:
		return {"error": "Invalid glTF JSON: " + source}
	var root := _glb_library_root()
	var relative := source if zip_entries else _glb_relative_path(source)
	if not _safe_zip_entry(relative):
		return {"error": "Model is outside the library: " + source}
	var items: Array[Dictionary] = [{"source": source, "relative": relative}]
	var seen := {relative: true}
	for section in ["buffers", "images"]:
		var entries: Variant = parsed.get(section, [])
		if not entries is Array:
			return {"error": "Invalid glTF %s: %s" % [section, source]}
		for entry in entries:
			if not entry is Dictionary or (entry.has("uri") and not entry["uri"] is String):
				return {"error": "Invalid glTF dependency: " + source}
			if not entry.has("uri") or entry["uri"].begins_with("data:"):
				continue
			var uri: String = entry["uri"].uri_decode()
			if uri.begins_with("/") or "\\" in uri or ":" in uri or "?" in uri or "#" in uri:
				return {"error": "Unsafe glTF dependency: " + uri}
			var dependency := relative.get_base_dir().path_join(uri).simplify_path()
			if not _safe_zip_entry(dependency):
				return {"error": "glTF dependency escapes the library: " + uri}
			if seen.has(dependency):
				continue
			var dependency_source := dependency if zip_entries else root.path_join(dependency)
			if zip_entries:
				if dependency not in folder_files:
					return {"error": "Missing or unsafe glTF dependency: " + dependency}
			elif not _safe_library_file(root, dependency):
				return {"error": "Missing or unsafe glTF dependency: " + dependency_source}
			seen[dependency] = true
			items.append({"source": dependency_source, "relative": dependency})
	return {"items": items if items.size() > 1 else single}


func _resolve_import_dependency(root: String, base: String, name: String, zip_entries: bool) -> Dictionary:
	var uri := name.replace("\\", "/").strip_edges().trim_prefix('"').trim_suffix('"')
	if uri.is_empty() or uri.begins_with("/") or ":" in uri:
		return {"error": "Unsafe dependency: " + name}
	var relative := base.get_base_dir().path_join(uri).simplify_path()
	if not _safe_zip_entry(relative):
		return {"error": "Dependency escapes the library: " + name}
	var source := relative if zip_entries else root.path_join(relative)
	if (zip_entries and relative not in folder_files) or (not zip_entries and not _safe_library_file(root, relative)):
		return {"error": "Missing or unsafe dependency: " + source}
	return {"source": source, "relative": relative}


func _read_import_text(source: String, zip_entries: bool) -> Dictionary:
	if zip_entries:
		var result := _read_zip_entry(source)
		if result.has("error"):
			return result
		return {"text": result["data"].get_string_from_utf8()}
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		return {"error": "Cannot read %s: %s" % [source, error_string(FileAccess.get_open_error())]}
	var text := file.get_as_text()
	file.close()
	return {"text": text}


func _mtl_texture_name(value: String) -> String:
	var parts := value.replace("\t", " ").split(" ", false)
	var index := 0
	while index < parts.size() and parts[index].begins_with("-"):
		var option := parts[index].to_lower()
		index += 1
		if option in ["-o", "-s", "-t"]:
			var count := 0
			while index < parts.size() and count < 3 and parts[index].is_valid_float():
				index += 1
				count += 1
			if count == 0:
				return ""
		elif option == "-mm":
			index += 2
		elif option in ["-blendu", "-blendv", "-cc", "-clamp", "-imfchan", "-type", "-texres", "-bm", "-boost"]:
			index += 1
		else:
			return ""
	if index >= parts.size():
		return ""
	return " ".join(parts.slice(index))


func _obj_import_group(source: String, zip_entries: bool) -> Dictionary:
	var root := _glb_library_root()
	var relative := source if zip_entries else _glb_relative_path(source)
	if not _safe_zip_entry(relative):
		return {"error": "Model is outside the library: " + source}
	var content := _read_import_text(source, zip_entries)
	if content.has("error"):
		return content
	var items: Array[Dictionary] = [{"source": source, "relative": relative}]
	var seen := {relative: true}
	for raw_line in str(content["text"]).split("\n"):
		var line := raw_line.get_slice("#", 0).strip_edges().replace("\t", " ")
		if not line.begins_with("mtllib "):
			continue
		var names := line.trim_prefix("mtllib ").strip_edges()
		var candidates := PackedStringArray([names])
		if _resolve_import_dependency(root, relative, names, zip_entries).has("error") and not names.begins_with('"'):
			candidates = names.split(" ", false)
		for name in candidates:
			var material := _resolve_import_dependency(root, relative, name, zip_entries)
			if material.has("error"):
				return material
			if seen.has(material["relative"]):
				continue
			seen[material["relative"]] = true
			items.append(material)
			var mtl := _read_import_text(material["source"], zip_entries)
			if mtl.has("error"):
				return mtl
			for raw_mtl_line in str(mtl["text"]).split("\n"):
				var mtl_line := raw_mtl_line.get_slice("#", 0).strip_edges().replace("\t", " ")
				var directive := mtl_line.get_slice(" ", 0).to_lower()
				if not directive.begins_with("map_") and directive not in ["bump", "disp", "decal", "refl", "norm"]:
					continue
				var texture_name := _mtl_texture_name(mtl_line.trim_prefix(mtl_line.get_slice(" ", 0)).strip_edges())
				if texture_name.is_empty():
					return {"error": "Unsupported or invalid MTL texture options: " + mtl_line}
				var texture := _resolve_import_dependency(root, material["relative"], texture_name, zip_entries)
				if texture.has("error"):
					return texture
				if not seen.has(texture["relative"]):
					seen[texture["relative"]] = true
					items.append(texture)
	if items.size() == 1:
		return {"items": [{"source": source, "relative": source.get_file()}]}
	return {"items": items}


func _safe_library_file(root: String, relative: String) -> bool:
	var directory := DirAccess.open(root)
	if directory == null or not _safe_zip_entry(relative):
		return false
	var components := relative.split("/")
	for index in components.size():
		if directory.is_link(components[index]):
			return false
		if index < components.size() - 1 and directory.change_dir(components[index]) != OK:
			return false
	return FileAccess.file_exists(root.path_join(relative))


func _confirm_replace_import() -> void:
	var job := pending_import
	pending_import = {}
	_execute_import(job)


func _execute_import(job: Dictionary) -> void:
	var copied := 0
	var primary_copied := 0
	var problems: Array = job["problems"]
	var failed: Dictionary = {}
	var ordered: Array = job["plan"].duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary): return not a["primary"] and b["primary"])
	for item in ordered:
		var source: String = item["source"]
		var target: String = item["target"]
		var missing_dependency := false
		for dependency in item["requires"]:
			if failed.has(dependency) or not FileAccess.file_exists(dependency):
				missing_dependency = true
				break
		if missing_dependency:
			failed[target] = true
			problems.append("%s: a required dependency could not be imported" % source)
			continue
		var resource_path := ProjectSettings.localize_path(target)
		if not _safe_import_destination(resource_path):
			failed[target] = true
			problems.append("Unsafe destination: " + target)
			continue
		var error := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		if error != OK:
			failed[target] = true
			problems.append("%s: %s" % [target, error_string(error)])
			continue
		var temporary := target + ".asset-manager-%s.tmp" % str(Time.get_ticks_usec())
		if job["zip"] and viewed_folder != job["archive"]:
			problems.append("ZIP archive changed before import.")
			break
		if not is_equal_approx(float(item["scale"]), 1.0):
			var scaled := _scaled_glb_data(source, job["zip"], item["scale"], item["center"])
			if scaled.has("error"):
				failed[target] = true
				problems.append(str(scaled["error"]))
				continue
			var output := FileAccess.open(temporary, FileAccess.WRITE)
			if output == null:
				error = FileAccess.get_open_error()
			else:
				output.store_buffer(scaled["data"])
				output.flush()
				error = output.get_error()
				output.close()
		elif not item["bundle_remaps"].is_empty() and source.get_extension().to_lower() in ["gd", "cs", "gdshader", "gdshaderinc", "tscn", "tres"]:
			var input := FileAccess.open(source, FileAccess.READ)
			if input == null:
				error = FileAccess.get_open_error()
			else:
				var text := input.get_as_text()
				input.close()
				for original in item["bundle_remaps"]:
					var destination: String = item["bundle_remaps"][original]
					text = text.replace('"' + original + '"', '"' + destination + '"')
					text = text.replace("'" + original + "'", "'" + destination + "'")
				var output := FileAccess.open(temporary, FileAccess.WRITE)
				if output == null:
					error = FileAccess.get_open_error()
				else:
					output.store_string(text)
					output.flush()
					error = output.get_error()
					output.close()
		elif job["zip"]:
			var result := _read_zip_entry(source)
			if result.has("error"):
				failed[target] = true
				problems.append(result["error"])
				continue
			var output := FileAccess.open(temporary, FileAccess.WRITE)
			if output == null:
				error = FileAccess.get_open_error()
			else:
				output.store_buffer(result["data"])
				output.flush()
				error = output.get_error()
				output.close()
		else:
			error = DirAccess.copy_absolute(source, temporary)
		if error == OK:
			if FileAccess.file_exists(target) and (job["policy"] != ImportPolicy.REPLACE or not item["replace"]):
				error = ERR_ALREADY_EXISTS
			else:
				error = DirAccess.rename_absolute(temporary, target)
		if error != OK:
			failed[target] = true
			if FileAccess.file_exists(temporary):
				DirAccess.remove_absolute(temporary)
			problems.append("%s: %s" % [source, error_string(error)])
		else:
			copied += 1
			if item["primary"]:
				primary_copied += 1
	if copied > 0:
		EditorInterface.get_resource_filesystem().scan()
	var message := "Copied %d of %d selected files (%d total including dependencies) to %s." % [primary_copied, job["requested"], copied, job["destination"]]
	if not problems.is_empty():
		message += "\n" + "\n".join(problems)
	_set_status(message, not problems.is_empty())


func _set_status(message: String, is_error: bool = false) -> void:
	status_message = message
	if is_error and info != null and not info.visible:
		info_toggle.set_pressed_no_signal(true)
		_set_info_visible(true)
	_update_info()
