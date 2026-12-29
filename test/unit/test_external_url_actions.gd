## Unit tests for FeedbackStation confirmation/pause/cursor/error flows and
## MainMenu / SceneTransition browser launch error banners.
class_name TestExternalUrlActions
extends GutTest


## Subclass of [FeedbackStation] overriding external URL, mouse mode, and clipboard for tests.
class MockFeedbackStation:
	extends FeedbackStation

	var simulated_open_error: Error = OK
	var simulated_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED
	var opened_urls: Array[String] = []
	var copied_urls: Array[String] = []
	var simulate_clipboard_available: bool = true

	func _open_external_url(url: String) -> Error:
		opened_urls.append(url)
		return simulated_open_error

	func _get_mouse_mode() -> Input.MouseMode:
		return simulated_mouse_mode

	func _set_mouse_mode(mode: Input.MouseMode) -> void:
		simulated_mouse_mode = mode

	func _copy_url_to_clipboard(url: String) -> bool:
		if not simulate_clipboard_available:
			return false
		copied_urls.append(url)
		return true


## Subclass of [MainMenu] overriding asset check, URL open, and clipboard for error banner tests.
class MockErrorMainMenu:
	extends MainMenu

	var simulated_open_error: Error = OK
	var simulate_clipboard_available: bool = true
	var opened_urls: Array[String] = []
	var copied_urls: Array[String] = []

	func _has_full_production_assets() -> bool:
		return false

	func _open_external_url(url: String) -> Error:
		opened_urls.append(url)
		return simulated_open_error

	func _copy_url_to_clipboard(url: String) -> bool:
		if not simulate_clipboard_available:
			return false
		copied_urls.append(url)
		return true


## Subclass of SceneTransition overriding asset check, URL open, and clipboard for error tests.
class MockErrorSceneTransition:
	extends "res://core/scene_transition.gd"

	var simulated_open_error: Error = OK
	var simulate_clipboard_available: bool = true
	var opened_urls: Array[String] = []
	var copied_urls: Array[String] = []

	func _has_full_production_assets() -> bool:
		return false

	func _open_external_url(url: String) -> Error:
		opened_urls.append(url)
		return simulated_open_error

	func _copy_url_to_clipboard(url: String) -> bool:
		if not simulate_clipboard_available:
			return false
		copied_urls.append(url)
		return true


var _saved_locale: String = "en"
var _saved_paused: bool = false
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	_saved_paused = get_tree().paused
	_saved_mouse_mode = Input.mouse_mode
	TranslationServer.set_locale("en")
	get_tree().paused = false
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)


func after_each() -> void:
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)
	get_tree().paused = _saved_paused
	TranslationServer.set_locale(_saved_locale)
	Input.mouse_mode = _saved_mouse_mode


## Builds a [MockFeedbackStation] with wired Label3D, Sprite3D, and InteractComponent children.
func _create_feedback_station(
	url: String = "https://forms.gle/JnrmTWLiLv5Mhzfg8",
	open_err: Error = OK,
	initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED,
) -> MockFeedbackStation:
	var station: MockFeedbackStation = MockFeedbackStation.new()
	station.form_url = url
	station.simulated_open_error = open_err
	station.simulated_mouse_mode = initial_mouse_mode

	var lbl: Label3D = Label3D.new()
	lbl.name = "Label3D"
	lbl.text = "Leave Feedback"
	station.add_child(lbl)
	station.label = lbl

	var spr: Sprite3D = Sprite3D.new()
	spr.name = "Sprite3D"
	station.add_child(spr)
	station.sprite = spr

	var ic: InteractComponent = InteractComponent.new()
	ic.name = "InteractComponent"
	station.add_child(ic)
	station.interact_comp = ic

	add_child_autofree(station)
	return station


## Builds a minimal [MockErrorMainMenu] with required unique-name controls.
func _create_mock_main_menu(open_err: Error = OK) -> MockErrorMainMenu:
	var menu: MockErrorMainMenu = MockErrorMainMenu.new()
	menu.simulated_open_error = open_err

	var game_label: Label = Label.new()
	game_label.name = "GameNameLabel"
	menu.add_child(game_label)
	game_label.owner = menu
	game_label.unique_name_in_owner = true

	var plate_center: CenterContainer = CenterContainer.new()
	plate_center.name = "PlateCenterContainer"
	menu.add_child(plate_center)
	plate_center.owner = menu
	plate_center.unique_name_in_owner = true

	var main_btns: VBoxContainer = VBoxContainer.new()
	main_btns.name = "MainButtons"
	plate_center.add_child(main_btns)
	main_btns.owner = menu
	main_btns.unique_name_in_owner = true

	for btn_name: String in [
		"Continue",
		"NewGame",
		"RestartGame",
		"SaveGame",
		"LoadGame",
		"Options",
		"DownloadAssetPack",
		"Exit",
	]:
		var btn: Button = Button.new()
		btn.name = btn_name
		main_btns.add_child(btn)
		btn.owner = menu
		btn.unique_name_in_owner = true

	var options_container: Control = Control.new()
	options_container.name = "CenterContainer"
	menu.add_child(options_container)
	options_container.owner = menu
	options_container.unique_name_in_owner = true

	add_child_autofree(menu)
	return menu


## Verifies FeedbackStation localizes Label3D on _ready() and updates on locale changes.
func test_feedback_station_localizes_label_3d() -> void:
	TranslationServer.set_locale("es")
	var station: MockFeedbackStation = _create_feedback_station()
	assert_eq(
		station.label.text,
		TranslationServer.translate("Leave Feedback"),
		"FeedbackStation Label3D must localize on _ready().",
	)
	assert_ne(
		station.label.text,
		"Leave Feedback",
		"Spanish locale should translate Leave Feedback.",
	)

	TranslationServer.set_locale("ru")
	station.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(
		station.label.text,
		TranslationServer.translate("Leave Feedback"),
		"FeedbackStation Label3D must refresh when locale changes to Russian.",
	)


## Verifies FeedbackStation pauses, frees cursor, guards re-entry, and restores state on cancel.
func test_feedback_station_confirm_dialog_and_cancel_restores_state() -> void:
	var station: MockFeedbackStation = _create_feedback_station(
		"https://forms.gle/JnrmTWLiLv5Mhzfg8", OK, Input.MOUSE_MODE_CAPTURED
	)
	assert_false(get_tree().paused, "SceneTree should start unpaused.")

	station.interact_comp.interacted.emit(null)

	var dlg: MenuConfirmDialog = station.get_confirm_dialog()
	assert_not_null(dlg, "FeedbackStation must create a MenuConfirmDialog.")
	assert_true(dlg.visible, "Confirmation dialog must open on interaction.")
	assert_eq(
		dlg.process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"Confirmation dialog must be pause-safe.",
	)
	assert_true(
		dlg.dialog_text.contains(station.form_url),
		"Confirmation dialog must display form_url.",
	)
	assert_true(get_tree().paused, "SceneTree must pause while confirmation dialog is open.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Mouse mode must switch to VISIBLE while confirmation dialog is open.",
	)
	assert_true(
		station.opened_urls.is_empty(),
		"External URL must not open before player confirms.",
	)

	# Repeated interaction while visible must be ignored and must not overwrite saved state.
	station.interact_comp.interacted.emit(null)
	assert_true(dlg.visible, "Dialog must remain open on duplicate interaction.")

	# Cancel must hide dialog and restore prior pause state and captured mouse mode.
	dlg.canceled.emit()
	assert_false(dlg.visible, "Dialog must hide on cancel.")
	assert_false(get_tree().paused, "SceneTree must unpause on cancel when previously unpaused.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_CAPTURED,
		"Mouse mode must restore to CAPTURED on cancel.",
	)
	assert_true(
		station.opened_urls.is_empty(),
		"Canceling must not launch the browser.",
	)


## Verifies FeedbackStation does not unpause or recapture mouse when tree was already paused.
func test_feedback_station_preserves_preexisting_pause_and_mouse_mode() -> void:
	get_tree().paused = true
	var station: MockFeedbackStation = _create_feedback_station(
		"https://forms.gle/JnrmTWLiLv5Mhzfg8", OK, Input.MOUSE_MODE_VISIBLE
	)

	station.interact_comp.interacted.emit(null)
	var dlg: MenuConfirmDialog = station.get_confirm_dialog()
	assert_not_null(dlg)
	assert_true(dlg.visible)

	dlg.canceled.emit()
	assert_true(
		get_tree().paused,
		"Canceling FeedbackStation must not unpause an already-paused SceneTree.",
	)
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Canceling FeedbackStation must preserve prior VISIBLE mouse mode.",
	)


## Verifies FeedbackStation opens the URL and restores state when confirmed and launch succeeds.
func test_feedback_station_confirm_ok_opens_url_and_restores_state() -> void:
	var station: MockFeedbackStation = _create_feedback_station(
		"https://forms.gle/JnrmTWLiLv5Mhzfg8", OK, Input.MOUSE_MODE_CAPTURED
	)

	station.interact_comp.interacted.emit(null)
	var dlg: MenuConfirmDialog = station.get_confirm_dialog()
	assert_not_null(dlg)
	dlg.confirmed.emit()

	assert_eq(
		station.opened_urls,
		["https://forms.gle/JnrmTWLiLv5Mhzfg8"],
		"Confirming must invoke _open_external_url with form_url.",
	)
	assert_false(get_tree().paused, "Successful open must restore unpaused SceneTree.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_CAPTURED,
		"Successful open must restore CAPTURED mouse mode.",
	)
	var err_dlg: AcceptDialog = station.get_error_dialog()
	assert_true(
		err_dlg == null or not err_dlg.visible,
		"Error dialog must not open on OK browser launch.",
	)


## Verifies invalid non-https:// URLs show a localized error dialog instead of opening the browser.
func test_feedback_station_invalid_url_shows_error_dialog() -> void:
	var station: MockFeedbackStation = _create_feedback_station(
		"http://insecure.example.com/form", OK, Input.MOUSE_MODE_CAPTURED
	)

	station.interact_comp.interacted.emit(null)

	assert_true(
		station.opened_urls.is_empty(),
		"Invalid non-https:// URL must never be passed to _open_external_url.",
	)
	var err_dlg: AcceptDialog = station.get_error_dialog()
	assert_not_null(err_dlg, "Invalid URL must open localized error dialog.")
	assert_true(err_dlg.visible, "Invalid URL error dialog must be visible.")
	assert_true(get_tree().paused, "SceneTree must pause while invalid URL error dialog is open.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Cursor must be visible while invalid URL error dialog is open.",
	)
	assert_eq(
		err_dlg.title,
		TranslationServer.translate(FeedbackStation.INVALID_URL_TITLE_KEY),
		"Invalid URL dialog title must be localized.",
	)

	err_dlg.confirmed.emit()
	assert_false(err_dlg.visible, "Closing invalid URL error dialog must hide it.")
	assert_false(get_tree().paused, "Closing invalid URL error dialog must restore pause state.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_CAPTURED,
		"Closing invalid URL error dialog must restore mouse mode.",
	)


## Verifies failed browser launch shows localized recovery dialog with URL and Copy URL action.
func test_feedback_station_open_failure_shows_copyable_error_dialog() -> void:
	var url: String = "https://forms.gle/JnrmTWLiLv5Mhzfg8"
	var station: MockFeedbackStation = _create_feedback_station(
		url, ERR_CANT_OPEN, Input.MOUSE_MODE_CAPTURED
	)

	station.interact_comp.interacted.emit(null)
	var confirm_dlg: MenuConfirmDialog = station.get_confirm_dialog()
	assert_not_null(confirm_dlg)
	confirm_dlg.confirmed.emit()

	assert_eq(station.opened_urls, [url], "Confirming must attempt to open form_url.")
	var err_dlg: AcceptDialog = station.get_error_dialog()
	assert_not_null(err_dlg, "Failed browser launch must open fallback error dialog.")
	assert_true(err_dlg.visible, "Fallback error dialog must be visible on ERR_CANT_OPEN.")
	assert_true(
		err_dlg.dialog_text.contains(url),
		"Fallback error dialog must include form_url for manual copy.",
	)
	assert_true(
		get_tree().paused,
		"SceneTree must stay paused while browser launch error dialog is open.",
	)
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Mouse cursor must remain VISIBLE while browser launch error dialog is open.",
	)

	# Trigger Copy URL custom action.
	err_dlg.custom_action.emit(StringName(FeedbackStation.COPY_URL_CUSTOM_ACTION))
	assert_eq(
		station.copied_urls,
		[url],
		"Copy URL action must copy form_url to clipboard.",
	)

	# Closing error dialog restores gameplay pause and mouse mode.
	err_dlg.confirmed.emit()
	assert_false(err_dlg.visible, "Error dialog must hide when closed.")
	assert_false(get_tree().paused, "Closing error dialog must restore unpaused SceneTree.")
	assert_eq(
		station.simulated_mouse_mode,
		Input.MOUSE_MODE_CAPTURED,
		"Closing error dialog must restore CAPTURED mouse mode.",
	)


## Verifies MainMenu surfaces ERR_CANT_OPEN in a MenuStatusBanner with URL and clipboard copy.
func test_main_menu_download_assets_error_banner_and_ok_clear() -> void:
	var menu: MockErrorMainMenu = _create_mock_main_menu(ERR_CANT_OPEN)
	assert_not_null(menu.download_assets_button)
	assert_true(menu.download_assets_button.visible)

	menu.download_assets_button.pressed.emit()

	assert_eq(menu.opened_urls, [AssetAvailability.FULL_ASSETS_URL])
	assert_eq(
		menu.copied_urls,
		[AssetAvailability.FULL_ASSETS_URL],
		"MainMenu must copy FULL_ASSETS_URL to clipboard when browser launch fails.",
	)
	var banner: MenuStatusBanner = menu.get_download_status_banner()
	assert_not_null(banner, "MainMenu must create DownloadStatusBanner on browser launch error.")
	assert_true(banner.visible, "DownloadStatusBanner must be visible on ERR_CANT_OPEN.")
	assert_eq(
		banner.get_tone(),
		MenuStatusBanner.Tone.ERROR,
		"DownloadStatusBanner must use MenuStatusBanner.Tone.ERROR.",
	)
	assert_true(
		banner.get_message_text().contains(AssetAvailability.FULL_ASSETS_URL),
		"DownloadStatusBanner must display AssetAvailability.FULL_ASSETS_URL.",
	)

	# Subsequent OK launch clears the error banner.
	menu.simulated_open_error = OK
	menu.download_assets_button.pressed.emit()
	assert_false(banner.visible, "DownloadStatusBanner must hide when a retry succeeds.")


## Verifies SceneTransition Escape overlay surfaces ERR_CANT_OPEN in MenuStatusBanner.
func test_scene_transition_escape_download_error_banner() -> void:
	var transition: MockErrorSceneTransition = MockErrorSceneTransition.new()
	transition.simulated_open_error = ERR_CANT_OPEN
	add_child_autofree(transition)
	transition.show_escape_overlay()

	var overlay: Control = transition.get_node_or_null("EscapeFallbackOverlay") as Control
	assert_not_null(overlay)
	var download_btn: Button = overlay.find_child("DownloadAssetsButton", true, false) as Button
	assert_not_null(download_btn)
	var banner: MenuStatusBanner = (
		overlay.find_child("EscapeStatusBanner", true, false) as MenuStatusBanner
	)
	assert_not_null(banner, "EscapeFallbackOverlay must include EscapeStatusBanner.")
	assert_false(banner.visible, "EscapeStatusBanner must start hidden.")

	download_btn.pressed.emit()

	assert_eq(transition.opened_urls, [AssetAvailability.FULL_ASSETS_URL])
	assert_eq(
		transition.copied_urls,
		[AssetAvailability.FULL_ASSETS_URL],
		"SceneTransition must copy FULL_ASSETS_URL to clipboard when browser launch fails.",
	)
	assert_true(banner.visible, "EscapeStatusBanner must show on ERR_CANT_OPEN.")
	assert_eq(
		banner.get_tone(),
		MenuStatusBanner.Tone.ERROR,
		"EscapeStatusBanner must use MenuStatusBanner.Tone.ERROR.",
	)
	assert_true(
		banner.get_message_text().contains(AssetAvailability.FULL_ASSETS_URL),
		"EscapeStatusBanner must display AssetAvailability.FULL_ASSETS_URL.",
	)

	# Subsequent OK launch clears the error banner.
	transition.simulated_open_error = OK
	download_btn.pressed.emit()
	assert_false(banner.visible, "EscapeStatusBanner must clear when a retry succeeds.")

	transition.dismiss_escape_overlay(true)
