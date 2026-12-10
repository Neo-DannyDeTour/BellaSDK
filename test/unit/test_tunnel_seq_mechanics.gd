## Unit tests for tunnel_seq gameplay systems: button, fan, plaque, train, gate, ladder.
class_name TestTunnelSeqMechanics
extends GutTest

## Preloaded emergency button scene under test.
const BTN_SCENE: PackedScene = preload("res://interactables/emergency_vent_button.tscn")
## Preloaded lethal wall fan scene under test.
const FAN_SCENE: PackedScene = preload("res://environment/lethal_wall_fan.tscn")
## Preloaded burning metro train scene under test.
const TRAIN_SCENE: PackedScene = preload("res://props/burning_train/burning_metro_train.tscn")
## Preloaded hermetic gate scene under test.
const GATE_SCENE: PackedScene = preload("res://interactables/metro_hermetic_gate.tscn")
## Preloaded dynamic metal ladder scene under test.
const LADDER_SCENE: PackedScene = preload("res://interactables/dynamic_metal_ladder.tscn")
## Preloaded player scene under test.
const PLAYER_SCENE: PackedScene = preload("res://player/player.tscn")


## Mock player body recording lethal damage and optional noclip state.
class MockVictimPlayer:
	extends CharacterBody3D

	## Mock system menu sub-object exposing [member flying].
	class MockSysMenu:
		extends Object

		## Noclip flying state flag.
		var flying: bool = false

	## Mock system menu reference matching [Player.system_menu].
	var system_menu: MockSysMenu = MockSysMenu.new()

	## Total damage received via [method take_damage].
	var damage_taken: int = 0

	## Accumulates lethal damage calls.
	func take_damage(amount: int) -> void:
		damage_taken += amount


## Verifies EmergencyVentButton one-time press, green->red shift, and fan/plaque shutdown.
func test_emergency_vent_button_shuts_down_fan_and_plaque() -> void:
	var btn: EmergencyVentButton = BTN_SCENE.instantiate() as EmergencyVentButton
	add_child_autoqfree(btn)

	var fan: LethalWallFan = FAN_SCENE.instantiate() as LethalWallFan
	add_child_autoqfree(fan)

	var plaque: VentilatorNeonPlaque = VentilatorNeonPlaque.new()
	plaque.name = "StatusPlaque"
	var sign_face: MeshInstance3D = MeshInstance3D.new()
	sign_face.name = "SignFace"
	plaque.add_child(sign_face)
	var glow: OmniLight3D = OmniLight3D.new()
	glow.name = "GlowLight"
	plaque.add_child(glow)
	add_child_autoqfree(plaque)

	btn.targets = [fan]
	btn.plaque_targets = [plaque]
	fan.status_plaques = [plaque]

	await wait_process_frames(2)

	assert_true(btn.is_ready(), "Button must start armed.")
	assert_true(fan.is_fan_spinning(), "LethalWallFan must start spinning.")
	assert_true(plaque.is_ventilator_on, "VentilatorNeonPlaque must start ON.")
	assert_almost_eq(
		btn.indicator_light.light_color.g, 1.0, 0.05, "Ready indicator must glow green."
	)

	watch_signals(btn)
	watch_signals(plaque)
	btn.press_button()
	await wait_process_frames(2)

	assert_signal_emitted(btn, &"pressed", "Button must emit pressed on first use.")
	assert_true(btn.has_been_pressed, "Button must latch has_been_pressed.")
	assert_false(btn.is_ready(), "One-time button must disable further presses.")
	assert_false(btn.interact_component.is_enabled, "InteractComponent must be disabled.")
	assert_almost_eq(
		btn.indicator_light.light_color.r, 1.0, 0.05, "Pressed indicator must turn red."
	)
	assert_false(fan.is_fan_spinning(), "Button must stop linked LethalWallFan.")
	assert_false(fan.blade_kill_zone.monitoring, "BladeKillZone must disable when fan stops.")
	assert_false(plaque.is_ventilator_on, "Plaque must switch to OFF.")
	assert_signal_emitted(plaque, &"state_changed", "Plaque must emit state_changed.")

	# Verify second press does nothing
	btn.press_button()
	assert_signal_emit_count(btn, &"pressed", 1, "One-time button must ignore second press.")


## Verifies LethalWallFan kills normal player and spares noclip player while spinning.
func test_lethal_wall_fan_blade_kill_zone() -> void:
	var fan: LethalWallFan = FAN_SCENE.instantiate() as LethalWallFan
	add_child_autoqfree(fan)
	await wait_process_frames(1)

	assert_eq(fan.rotator.axis, 0, "Fan rotator must spin around X axis.")
	assert_almost_eq(fan.rotator.speed, 6.5, 0.01, "Fan rotator default speed must be 6.5.")

	var victim: MockVictimPlayer = MockVictimPlayer.new()
	add_child_autoqfree(victim)

	victim.system_menu.flying = true
	fan._on_blade_kill_zone_body_entered(victim)
	assert_eq(victim.damage_taken, 0, "Noclip flying player must not be killed by fan blades.")

	victim.system_menu.flying = false
	fan._on_blade_kill_zone_body_entered(victim)
	assert_eq(victim.damage_taken, 9999, "Spinning fan blades must deal 9999 lethal damage.")

	watch_signals(fan)
	fan.stop_fan(0.05)
	await wait_seconds(0.12)
	assert_signal_emitted(fan, &"fan_stopped", "Fan must emit fan_stopped after spin-down.")
	fan._on_blade_kill_zone_body_entered(victim)
	assert_eq(victim.damage_taken, 9999, "Stopped fan must not deal damage.")
	victim.system_menu.free()


## Verifies VentilatorNeonPlaque swaps SignFace material and GlowLight color/energy.
func test_ventilator_neon_plaque_material_and_light_swap() -> void:
	var plaque: VentilatorNeonPlaque = VentilatorNeonPlaque.new()
	var sign_face: MeshInstance3D = MeshInstance3D.new()
	sign_face.name = "SignFace"
	plaque.add_child(sign_face)
	var glow: OmniLight3D = OmniLight3D.new()
	glow.name = "GlowLight"
	plaque.add_child(glow)

	var mat_on: StandardMaterial3D = StandardMaterial3D.new()
	var mat_off: StandardMaterial3D = StandardMaterial3D.new()
	plaque.on_material = mat_on
	plaque.off_material = mat_off
	add_child_autoqfree(plaque)
	await wait_process_frames(1)

	assert_eq(sign_face.material_override, mat_on, "SignFace must start with ON material.")
	assert_true(plaque.on_light_color.g > plaque.on_light_color.r, "ON glow color must be green.")
	assert_true(plaque.off_light_color.r > plaque.off_light_color.g, "OFF glow color must be red.")
	assert_eq(glow.light_color, plaque.on_light_color, "GlowLight must start with ON color.")
	plaque.power_off()
	assert_eq(sign_face.material_override, mat_off, "power_off must swap to OFF material.")
	assert_eq(glow.light_color, plaque.off_light_color, "GlowLight must switch to OFF color.")
	plaque.power_on()
	assert_eq(sign_face.material_override, mat_on, "power_on must restore ON material.")
	assert_eq(glow.light_color, plaque.on_light_color, "GlowLight must restore ON color.")


## Verifies BurningMetroTrain starts hidden/idle, launches along travel_offset, and hides again.
func test_burning_metro_train_launch_and_sleep() -> void:
	var train: BurningMetroTrain = TRAIN_SCENE.instantiate() as BurningMetroTrain
	add_child_autoqfree(train)
	await wait_process_frames(1)

	assert_false(train.visible, "BurningMetroTrain must start hidden.")
	assert_false(train.is_processing(), "BurningMetroTrain must start with _process disabled.")
	assert_eq(
		train.travel_offset, Vector3(0.0, 0.0, 110.0), "Default travel_offset must be +110 Z."
	)

	watch_signals(train)
	train.launch_train(0.12)
	assert_true(train.visible, "launch_train must unhide BurningMetroTrain.")
	assert_true(train.is_processing(), "launch_train must enable light flicker processing.")

	await wait_seconds(0.06)
	assert_true(
		train.train_body.position.z > 10.0,
		"TrainBody must translate along travel_offset during passby."
	)

	await wait_seconds(0.15)
	assert_signal_emitted(train, &"train_passed", "train_passed must emit once passby finishes.")
	assert_false(train.visible, "BurningMetroTrain must hide again after passby.")
	assert_false(train.is_processing(), "BurningMetroTrain must disable _process after passby.")


## Verifies MetroHermeticGate open start, immediate TunnelBlocker activation, and close tween.
func test_metro_hermetic_gate_close_and_blocker() -> void:
	var gate: MetroHermeticGate = GATE_SCENE.instantiate() as MetroHermeticGate
	add_child_autoqfree(gate)
	await wait_process_frames(1)

	assert_almost_eq(gate.gate_leaf.position.y, 3.55, 0.01, "GateLeaf must start raised open.")
	assert_eq(gate.tunnel_blocker.collision_layer, 0, "TunnelBlocker must start disabled.")

	watch_signals(gate)
	gate.close_gate(0.1)
	assert_ne(
		gate.tunnel_blocker.collision_layer, 0, "close_gate must enable TunnelBlocker immediately."
	)

	await wait_seconds(0.18)
	assert_almost_eq(gate.gate_leaf.position.y, 0.0, 0.01, "GateLeaf must lower to Y=0.")
	assert_signal_emitted(gate, &"gate_closed", "close_gate must emit gate_closed.")


## Verifies DynamicMetalLadder extends Ladder and rebuilds non-CSG MultiMeshInstance3D parts.
func test_dynamic_metal_ladder_multimesh_rebuild() -> void:
	var ladder: DynamicMetalLadder = LADDER_SCENE.instantiate() as DynamicMetalLadder
	add_child_autoqfree(ladder)
	await wait_process_frames(2)

	assert_true(ladder is Ladder, "DynamicMetalLadder must inherit Ladder.")
	var csg_nodes: Array[Node] = ladder.find_children("*", "CSGShape3D", true, false)
	assert_eq(csg_nodes.size(), 0, "DynamicMetalLadder must not contain CSG nodes.")

	var rails_mm: MultiMeshInstance3D = ladder.get_node("RailsMultiMesh") as MultiMeshInstance3D
	var rungs_mm: MultiMeshInstance3D = ladder.get_node("RungsMultiMesh") as MultiMeshInstance3D
	var brackets_mm: MultiMeshInstance3D = (
		ladder.get_node("BracketsMultiMesh") as MultiMeshInstance3D
	)
	assert_eq(rails_mm.multimesh.instance_count, 2, "RailsMultiMesh must render 2 vertical rails.")
	var initial_rungs: int = rungs_mm.multimesh.instance_count
	assert_true(initial_rungs >= 8, "4m ladder must generate >= 8 rungs.")
	assert_true(brackets_mm.multimesh.instance_count >= 4, "Must generate wall standoff brackets.")

	ladder.ladder_height = 8.0
	await wait_process_frames(2)
	assert_almost_eq(ladder.ladder_size.y, 8.0, 0.01, "ladder_size.y must track ladder_height.")
	assert_true(
		rungs_mm.multimesh.instance_count > initial_rungs,
		"Increasing ladder_height must increase MultiMesh rung count."
	)


## Verifies Bella stretched hands pose, layer promotion, and weapon holder hide/restore.
func test_bella_psychic_brace_pose_and_layers() -> void:
	var player: Player = PLAYER_SCENE.instantiate() as Player
	add_child_autoqfree(player)
	await wait_physics_frames(2)

	var body_ctrl: PlayerBodyController = player.bella_body
	assert_not_null(body_ctrl, "Player must resolve BellaBody.")
	var skel: Skeleton3D = body_ctrl.get_skeleton()
	var arms_mesh: MeshInstance3D = (
		body_ctrl.model_root.find_child("Bella_Arms", true, false) as MeshInstance3D
	)
	var gloves_mesh: MeshInstance3D = (
		body_ctrl.model_root.find_child("Bella_Gloves", true, false) as MeshInstance3D
	)
	assert_eq(
		arms_mesh.layers, CollisionLayers.RENDER_MASK_PLAYER, "Arms must start on player layer."
	)

	var holder: Node3D = player.weapon_inventory_component.weapon_holder
	holder.visible = true

	player.set_psychic_brace_active(true)
	assert_false(holder.visible, "Psychic brace must hide weapon_holder.")
	await wait_physics_frames(20)

	assert_true(
		body_ctrl.get_psychic_brace_alpha() > 0.85,
		"Brace alpha must blend upward during physics process."
	)
	assert_eq(
		arms_mesh.layers,
		CollisionLayers.RENDER_MASK_ENVIRONMENT,
		"Bella_Arms must promote to environment render layer while bracing."
	)
	assert_eq(
		gloves_mesh.layers,
		CollisionLayers.RENDER_MASK_ENVIRONMENT,
		"Bella_Gloves must promote to environment render layer while bracing."
	)

	var l_hand_idx: int = skel.find_bone(&"LeftHand")
	var r_hand_idx: int = skel.find_bone(&"RightHand")
	var l_hand_pos: Vector3 = skel.get_bone_global_pose(l_hand_idx).origin
	var r_hand_pos: Vector3 = skel.get_bone_global_pose(r_hand_idx).origin
	assert_true(
		l_hand_pos.z > 0.20 and r_hand_pos.z > 0.20,
		"LeftHand and RightHand must stretch forward (+Z in skeleton space)."
	)
	assert_true(
		l_hand_pos.y > 1.30 and r_hand_pos.y > 1.30, "Hands must raise up toward eye level."
	)

	player.set_psychic_brace_active(false)
	assert_true(holder.visible, "Deactivating brace must restore weapon_holder visibility.")
	await wait_physics_frames(35)
	assert_eq(
		arms_mesh.layers,
		CollisionLayers.RENDER_MASK_PLAYER,
		"Bella_Arms must restore to RENDER_MASK_PLAYER when lowered."
	)
