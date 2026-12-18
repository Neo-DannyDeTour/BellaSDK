## Unit tests verifying gameplay string localization across en, es, and ru locales.
class_name TestGameplayLocalization
extends GutTest

@warning_ignore("inferred_declaration")
const TTS_MANAGER_SCRIPT := preload("res://core/audio/tts_manager.gd")
const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")

## Saved locale restored after each test to prevent cross-test pollution.
var _saved_locale: String = "en"


## Captures spoken utterances for deterministic TTS localization assertions.
class SpyTTSBackend:
	extends TTS_MANAGER_SCRIPT.TTSBackendAdapter

	## Spoken utterances recorded in dispatch order.
	var spoken_texts: Array[String] = []

	## Counts how many times locale-change invalidation was triggered.
	var locale_change_count: int = 0

	## Returns backend identifier.
	func get_backend_name() -> String:
		return "spy_backend"

	## Always reports available.
	func is_available() -> bool:
		return true

	## Records spoken text.
	func speak(text: String, _interrupt: bool = true) -> bool:
		spoken_texts.append(text)
		return true

	## Tracks locale change notifications.
	func on_locale_changed() -> void:
		locale_change_count += 1


## Saves the current locale before each test.
func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


## Restores the saved locale after each test.
func after_each() -> void:
	TranslationServer.set_locale(_saved_locale)


## Verifies all 7 HintTrigger presets and fallback key names translate for es and ru.
func test_hint_trigger_presets_and_fallbacks_localize() -> void:
	var trigger: HintTrigger = HintTrigger.new()
	add_child_autofree(trigger)

	var expected_es: Dictionary = {
		HintTrigger.HintType.INTERACT: "Presiona [interact] para interactuar.",
		HintTrigger.HintType.JUMP: "Presiona [jump] para saltar.",
		HintTrigger.HintType.CROUCH: "Presiona [crouch] para agacharte.",
		HintTrigger.HintType.SPRINT: "Presiona [sprint] para correr.",
		HintTrigger.HintType.FLASHLIGHT:
		"Presiona [flashlight] para encender o apagar la linterna.",
		HintTrigger.HintType.ZOOM: "Presiona [zoom] para hacer zoom.",
		HintTrigger.HintType.MOVE_HEAVY: "Presiona [interact] para mover objetos pesados.",
	}
	var expected_ru: Dictionary = {
		HintTrigger.HintType.INTERACT: "Нажмите [interact], чтобы взаимодействовать.",
		HintTrigger.HintType.JUMP: "Нажмите [jump], чтобы прыгнуть.",
		HintTrigger.HintType.CROUCH: "Нажмите [crouch], чтобы присесть.",
		HintTrigger.HintType.SPRINT: "Нажмите [sprint], чтобы бежать.",
		HintTrigger.HintType.FLASHLIGHT: "Нажмите [flashlight], чтобы переключить фонарик.",
		HintTrigger.HintType.ZOOM: "Нажмите [zoom], чтобы приблизить.",
		HintTrigger.HintType.MOVE_HEAVY: "Нажмите [interact], чтобы перемещать тяжелые объекты.",
	}

	TranslationServer.set_locale("es")
	for hint_key: int in expected_es.keys():
		trigger.hint_type = hint_key as HintTrigger.HintType
		var raw_msg: String = trigger._get_raw_message()
		assert_eq(raw_msg, expected_es[hint_key], "Spanish HintTrigger template must match.")
		var formatted: String = trigger._format_message_with_keys(raw_msg)
		assert_false(
			formatted.contains("[interact]") or formatted.contains("[jump]"),
			"Dynamic action token must be replaced after translation."
		)

	TranslationServer.set_locale("ru")
	for hint_key: int in expected_ru.keys():
		trigger.hint_type = hint_key as HintTrigger.HintType
		var raw_msg: String = trigger._get_raw_message()
		assert_eq(raw_msg, expected_ru[hint_key], "Russian HintTrigger template must match.")


## Verifies NoteItem, PuzzleSocket, PickableObject, and EnvChapterTrigger localize strings.
func test_interactables_and_chapter_trigger_localize() -> void:
	var note: NoteItem = NoteItem.new()
	add_child_autofree(note)

	TranslationServer.set_locale("es")
	assert_eq(note.get_interaction_prompt(), "Leer nota")

	TranslationServer.set_locale("ru")
	assert_eq(note.get_interaction_prompt(), "Прочитать записку")

	var socket: PuzzleSocket = PuzzleSocket.new()
	var socket_label: Label3D = Label3D.new()
	socket_label.name = "Label3D"
	socket.add_child(socket_label)
	socket.label = socket_label
	add_child_autofree(socket)

	socket.is_powered = false
	TranslationServer.set_locale("es")
	socket._on_socket_focused()
	assert_eq(socket_label.text, "Encuentra el enchufe")

	TranslationServer.set_locale("ru")
	socket._on_socket_focused()
	assert_eq(socket_label.text, "Найдите вилку")

	var chapter_trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	chapter_trigger.chapter_name = "Chapter 1"
	add_child_autofree(chapter_trigger)

	var captured_chapters: Array[String] = []
	var chapter_cb: Callable = func(
		chapter_name: String, _style: int, _dur: float, _color: Color
	) -> void:
		captured_chapters.append(chapter_name)

	var mock_player: Node3D = Node3D.new()
	add_child_autofree(mock_player)
	Events.chapter_triggered.connect(chapter_cb)
	TranslationServer.set_locale("es")
	chapter_trigger._on_player_entered(mock_player)
	TranslationServer.set_locale("ru")
	chapter_trigger._on_player_entered(mock_player)
	Events.chapter_triggered.disconnect(chapter_cb)

	assert_eq(captured_chapters.size(), 2)
	assert_eq(captured_chapters[0], "Capítulo 1")
	assert_eq(captured_chapters[1], "Глава 1")


## Verifies player warnings, NotificationHUD, and SubtitleLayer idempotent tr() fallbacks.
func test_hud_fallbacks_are_idempotent() -> void:
	var hud: NotificationHUD = NotificationHUD.new()
	var warn_container: Control = Control.new()
	warn_container.name = "WarningContainer"
	var warn_label: Label = Label.new()
	warn_label.name = "WarningLabel"
	warn_container.add_child(warn_label)
	hud.add_child(warn_container)
	var note_overlay: CanvasLayer = CanvasLayer.new()
	note_overlay.name = "NoteOverlayUI"
	var note_text: RichTextLabel = RichTextLabel.new()
	note_text.name = "NoteText"
	note_overlay.add_child(note_text)
	hud.add_child(note_overlay)
	var vault_container: Control = Control.new()
	vault_container.name = "VaultPromptContainer"
	var vault_icon: TextureRect = TextureRect.new()
	vault_icon.name = "VaultKeyIcon"
	vault_container.add_child(vault_icon)
	hud.add_child(vault_container)
	add_child_autofree(hud)

	TranslationServer.set_locale("es")
	hud.show_warning_message("Cannot jump while carrying a heavy object.", 1.0)
	assert_eq(warn_label.text, "No puedes saltar mientras cargas un objeto pesado.")

	# Already-translated text must pass through unchanged.
	hud.show_warning_message("No puedes saltar mientras cargas un objeto pesado.", 1.0)
	assert_eq(warn_label.text, "No puedes saltar mientras cargas un objeto pesado.")

	TranslationServer.set_locale("ru")
	hud.show_warning_message("Wolves cannot operate machinery.", 1.0)
	assert_eq(warn_label.text, "Волки не могут управлять механизмами.")

	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel

	sub_layer.set(&"is_subtitles_enabled", true)
	sub_layer.set(&"is_speaker_name_shown", true)
	TranslationServer.set_locale("es")
	sub_layer.call(
		&"show_subtitle", "Developer Note", "Cannot sprint while carrying a heavy object.", 2.0
	)
	assert_true(sub_label.text.contains("Nota del desarrollador"))
	assert_true(sub_label.text.contains("No puedes correr mientras cargas un objeto pesado."))


## Verifies TTSManager translates startup greeting and resets native voice cache on locale change.
func test_tts_manager_localization_and_voice_cache_reset() -> void:
	var tts: Node = TTS_MANAGER_SCRIPT.new()
	add_child_autofree(tts)

	var spy_backend: SpyTTSBackend = SpyTTSBackend.new()
	tts.call(&"set_backend", spy_backend)
	tts.call(&"set_tts_enabled", true)

	TranslationServer.set_locale("es")
	tts.call(&"play_startup_message")
	assert_eq(spy_backend.spoken_texts.size(), 1)
	assert_eq(spy_backend.spoken_texts[0], "Texto a voz activado. Bienvenido a Bella SDK.")
	assert_gte(spy_backend.locale_change_count, 1)

	TranslationServer.set_locale("ru")
	tts.call(&"play_startup_message")
	assert_eq(spy_backend.spoken_texts.size(), 2)
	assert_eq(
		spy_backend.spoken_texts[1],
		"Преобразование текста в речь включено. Добро пожаловать в Bella SDK."
	)

	var native_backend: TTS_MANAGER_SCRIPT.NativeDisplayServerBackend = (
		TTS_MANAGER_SCRIPT.NativeDisplayServerBackend.new()
	)
	native_backend._voices_probed = true
	native_backend._cached_voice_id = "en_voice_mock"
	tts.call(&"set_backend", native_backend)

	tts.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_false(
		native_backend._voices_probed,
		"NOTIFICATION_TRANSLATION_CHANGED must reset _voices_probed on NativeDisplayServerBackend."
	)
	assert_eq(
		native_backend._cached_voice_id,
		"",
		"NOTIFICATION_TRANSLATION_CHANGED must clear _cached_voice_id."
	)
