## Test mock for [Player] assembling default stubs, bypassing hardware captures.
class_name MockPlayer
extends Player

## Tracks the last damage value applied via [method take_damage].
var last_damage: int = 0

## Tracks the last heal value applied via [method heal].
var last_heal: int = 0


## Lifecycle initialization assembling mock components into the hierarchy.
func _init() -> void:
	print("MockPlayer: _init() called.")
	var mock_loco: MockLocomotion = MockLocomotion.new()
	mock_loco.name = "MockLocomotion"
	locomotion_component = mock_loco
	add_child(mock_loco)

	var mock_menu: MockSystemMenu = MockSystemMenu.new()
	mock_menu.name = "MockSystemMenu"
	system_menu = mock_menu
	add_child(mock_menu)

	var mock_cam: CameraController = CameraController.new()
	mock_cam.name = "MockCameraController"
	camera_controller = mock_cam
	add_child(mock_cam)

	var mock_interact: MockInteraction = MockInteraction.new()
	mock_interact.name = "MockInteractionComponent"
	interaction_component = mock_interact
	add_child(mock_interact)

	var mock_env: MockEnvironment = MockEnvironment.new()
	mock_env.name = "MockEnvironmentComponent"
	environment_component = mock_env
	add_child(mock_env)

	var mock_stats: MockStats = MockStats.new()
	mock_stats.name = "MockStatsComponent"
	stats_component = mock_stats
	add_child(mock_stats)

	var components_container: Node = Node.new()
	components_container.name = "Components"
	add_child(components_container)

	var local_health: HealthComponent = HealthComponent.new()
	local_health.name = "HealthComponent"
	components_container.add_child(local_health)
	health_component = local_health


## Overridden mouse capture stub to prevent OS mouse capture during test runs.
func _capture_mouse() -> void:
	print("MockPlayer: _capture_mouse() skipped for automated testing.")


## Simulates player damage routing and records applied damage values.
## [param amount] The health reduction magnitude.
## [param source_position] Optional hit origin (`Vector3.INF` for non-directional damage).
func take_damage(amount: int, source_position: Vector3 = Vector3.INF) -> void:
	print("MockPlayer: take_damage() called with: ", amount)
	last_damage = amount
	if is_instance_valid(health_component) and health_component.has_method("take_damage"):
		health_component.take_damage(amount, source_position)


## Simulates player healing routing and records applied healing values.
## [param amount] The health restoration magnitude.
func heal(amount: int) -> void:
	print("MockPlayer: heal() called with: ", amount)
	last_heal = amount
	if is_instance_valid(health_component) and health_component.has_method("heal"):
		health_component.heal(amount)


## Mock system menu controller providing inert stubs for testing.
class MockSystemMenu:
	extends SystemMenuController

	## Stub constructor setting unpausable process mode for test controllers.
	func _init() -> void:
		print("MockSystemMenu: _init() called.")
		process_mode = Node.PROCESS_MODE_ALWAYS

	## Stubs ready hook to prevent instantiating full main menu UI in unit tests.
	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	## Inert stub simulating system menu pause toggle.
	func toggle_pause() -> void:
		print("MockSystemMenu: toggle_pause() called.")


## Mock interaction component satisfying [PlayerInteractionComponent] typing.
class MockInteraction:
	extends PlayerInteractionComponent

	## Stub constructor setting unpausable process mode.
	func _init() -> void:
		print("MockInteraction: _init() called.")


## Mock environment component satisfying [PlayerEnvironmentComponent] typing.
class MockEnvironment:
	extends PlayerEnvironmentComponent

	## Stub constructor setting unpausable process mode.
	func _init() -> void:
		print("MockEnvironment: _init() called.")


## Mock stats component satisfying [PlayerStatsComponent] typing.
class MockStats:
	extends PlayerStatsComponent

	## Stub constructor setting unpausable process mode.
	func _init() -> void:
		print("MockStats: _init() called.")
