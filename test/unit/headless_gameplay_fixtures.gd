## Reusable headless test fixtures assembling gameplay node trees without binary art assets.
class_name HeadlessGameplayFixtures
extends RefCounted

## Preloaded script for [code]interactables/gas_stove.gd[/code] (no global class_name).
const GAS_STOVE_SCRIPT: GDScript = preload("res://interactables/gas_stove.gd")

## Humanoid bone hierarchy (name, parent_idx, local rest position) for [GodivaFollower] & IK.
const HUMANOID_BONES: Array[Array] = [
	["Hips", -1, Vector3(0.0, 0.95, 0.0)],
	["Spine", 0, Vector3(0.0, 0.12, 0.0)],
	["Chest", 1, Vector3(0.0, 0.16, 0.0)],
	["UpperChest", 2, Vector3(0.0, 0.14, 0.0)],
	["Neck", 3, Vector3(0.0, 0.12, 0.0)],
	["Head", 4, Vector3(0.0, 0.12, 0.0)],
	["LeftUpperLeg", 0, Vector3(-0.10, -0.05, 0.0)],
	["LeftLowerLeg", 6, Vector3(0.0, -0.42, 0.0)],
	["LeftFoot", 7, Vector3(0.0, -0.40, 0.0)],
	["RightUpperLeg", 0, Vector3(0.10, -0.05, 0.0)],
	["RightLowerLeg", 9, Vector3(0.0, -0.42, 0.0)],
	["RightFoot", 10, Vector3(0.0, -0.40, 0.0)],
	["LeftUpperArm", 3, Vector3(-0.18, 0.06, 0.0)],
	["LeftLowerArm", 12, Vector3(-0.26, 0.0, 0.0)],
	["LeftHand", 13, Vector3(-0.24, 0.0, 0.0)],
	["RightUpperArm", 3, Vector3(0.18, 0.06, 0.0)],
	["RightLowerArm", 15, Vector3(0.26, 0.0, 0.0)],
	["RightHand", 16, Vector3(0.24, 0.0, 0.0)],
]

## 17 articulated mannequin bone definitions (name, parent_idx, rest position).
const MANNEQUIN_BONES: Array[Array] = [
	["Pelvis", -1, Vector3(0.0, 1.0, 0.0)],
	["Waist", 0, Vector3(0.0, 0.18, 0.0)],
	["Chest", 1, Vector3(0.0, 0.22, 0.0)],
	["Neck", 2, Vector3(0.0, 0.20, 0.0)],
	["Head", 3, Vector3(0.0, 0.12, 0.0)],
	["UpperArm.L", 2, Vector3(-0.20, 0.14, 0.0)],
	["LowerArm.L", 5, Vector3(-0.28, 0.0, 0.0)],
	["Hand.L", 6, Vector3(-0.24, 0.0, 0.0)],
	["UpperArm.R", 2, Vector3(0.20, 0.14, 0.0)],
	["LowerArm.R", 8, Vector3(0.28, 0.0, 0.0)],
	["Hand.R", 9, Vector3(0.24, 0.0, 0.0)],
	["UpperLeg.L", 0, Vector3(-0.12, -0.06, 0.0)],
	["LowerLeg.L", 11, Vector3(0.0, -0.44, 0.0)],
	["Foot.L", 12, Vector3(0.0, -0.42, 0.0)],
	["UpperLeg.R", 0, Vector3(0.12, -0.06, 0.0)],
	["LowerLeg.R", 14, Vector3(0.0, -0.44, 0.0)],
	["Foot.R", 15, Vector3(0.0, -0.42, 0.0)],
]

## Minimal animation clips registered on headless [GodivaFollower] fixtures.
const GODIVA_CLIPS: Array[StringName] = [
	&"idle",
	&"walk",
	&"run",
	&"crouch_idle",
	&"crouch_walk",
	&"prone_idle",
	&"prone_crawl",
	&"wall_hug_idle",
	&"sidestep_left",
	&"sidestep_right",
	&"turn_left",
	&"turn_right",
]


## Builds a [Skeleton3D] populated from [param bone_defs] ([code][name, parent, pos][/code]).
static func build_skeleton(bone_defs: Array[Array], node_name: String = "Skeleton3D") -> Skeleton3D:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.name = node_name
	for entry: Array in bone_defs:
		var bone_name: String = entry[0] as String
		var parent_idx: int = entry[1] as int
		var rest_pos: Vector3 = entry[2] as Vector3
		var idx: int = skel.add_bone(bone_name)
		if parent_idx >= 0:
			skel.set_bone_parent(idx, parent_idx)
		skel.set_bone_rest(idx, Transform3D(Basis.IDENTITY, rest_pos))
	skel.reset_bone_poses()
	return skel


## Builds an [AnimationPlayer] containing empty looping-capable clips for [param clip_names].
static func build_animation_player(
	clip_names: Array[StringName], node_name: String = "AnimationPlayer"
) -> AnimationPlayer:
	var anim_player: AnimationPlayer = AnimationPlayer.new()
	anim_player.name = node_name
	var lib: AnimationLibrary = AnimationLibrary.new()
	for clip_name: StringName in clip_names:
		var anim: Animation = Animation.new()
		anim.length = 0.5
		lib.add_animation(clip_name, anim)
	anim_player.add_animation_library(&"", lib)
	return anim_player


## Builds a headless [GodivaFollower] with [NavigationAgent3D], humanoid rig, and IK controller.
static func build_godiva_follower(node_name: String = "Godiva") -> GodivaFollower:
	var follower: GodivaFollower = GodivaFollower.new()
	follower.name = node_name
	follower.collision_layer = CollisionLayers.MASK_INTERACTIVE
	follower.collision_mask = CollisionLayers.MASK_SOLID_WORLD | CollisionLayers.MASK_PLAYER
	follower.default_animation = &"idle"

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = GodivaFollower.DEFAULT_CAPSULE_RADIUS
	cap.height = GodivaFollower.STAND_CAPSULE_HEIGHT
	col.shape = cap
	col.position = Vector3(0.0, 0.82, 0.0)
	follower.add_child(col)

	var nav: NavigationAgent3D = NavigationAgent3D.new()
	nav.name = "NavigationAgent3D"
	nav.path_desired_distance = 0.4
	nav.target_desired_distance = 2.0
	nav.height = GodivaFollower.STAND_CAPSULE_HEIGHT
	nav.radius = GodivaFollower.DEFAULT_CAPSULE_RADIUS
	follower.add_child(nav)

	var vis: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	vis.name = "VisibleOnScreenNotifier3D"
	vis.aabb = AABB(Vector3(-0.45, 0.0, -0.45), Vector3(0.9, 1.72, 0.9))
	follower.add_child(vis)

	var model_root: Node3D = Node3D.new()
	model_root.name = "GodivaModel"
	var skel: Skeleton3D = build_skeleton(HUMANOID_BONES)
	model_root.add_child(skel)
	var anim_player: AnimationPlayer = build_animation_player(GODIVA_CLIPS)
	model_root.add_child(anim_player)
	follower.add_child(model_root)

	var look_target: Marker3D = Marker3D.new()
	look_target.name = "LookTarget"
	look_target.position = Vector3(0.0, 1.48, -3.0)
	follower.add_child(look_target)

	var ik: GodivaIKController = GodivaIKController.new()
	ik.name = "GodivaIKController"
	follower.add_child(ik)

	follower.nav_agent = nav
	follower.collision_shape = col
	follower.ik_controller = ik
	follower.model_root = model_root
	follower.visibility_notifier = vis
	return follower


## Builds a headless [FenceDoor] with static frame, animatable leaf, touch area, and stub meshes.
static func build_fence_door(node_name: String = "FenceDoor") -> FenceDoor:
	var door: FenceDoor = FenceDoor.new()
	door.name = node_name
	door.swing_duration = 0.05

	var frame_body: StaticBody3D = StaticBody3D.new()
	frame_body.name = "FrameBody"
	var frame_col: CollisionShape3D = CollisionShape3D.new()
	frame_col.shape = BoxShape3D.new()
	frame_body.add_child(frame_col)
	door.add_child(frame_body)

	var leaf_body: AnimatableBody3D = AnimatableBody3D.new()
	leaf_body.name = "DoorLeaf"
	var leaf_col: CollisionShape3D = CollisionShape3D.new()
	leaf_col.shape = BoxShape3D.new()
	leaf_body.add_child(leaf_col)

	var touch_area: Area3D = Area3D.new()
	touch_area.name = "TouchArea"
	var touch_col: CollisionShape3D = CollisionShape3D.new()
	touch_col.shape = BoxShape3D.new()
	touch_area.add_child(touch_col)
	leaf_body.add_child(touch_area)
	door.add_child(leaf_body)

	var model_root: Node3D = Node3D.new()
	model_root.name = "FenceDoorModel"
	var frame_mesh: MeshInstance3D = MeshInstance3D.new()
	frame_mesh.name = FenceDoor.NODE_GLB_FRAME
	frame_mesh.mesh = BoxMesh.new()
	model_root.add_child(frame_mesh)
	var leaf_mesh: MeshInstance3D = MeshInstance3D.new()
	leaf_mesh.name = FenceDoor.NODE_GLB_LEAF
	leaf_mesh.mesh = BoxMesh.new()
	model_root.add_child(leaf_mesh)
	door.add_child(model_root)

	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	door.add_child(interact_comp)
	return door


## Builds a headless [MannequinRagdoll] with 17-bone [Skeleton3D], mesh, and [HealthComponent].
static func build_mannequin_ragdoll(node_name: String = "MannequinRagdoll") -> MannequinRagdoll:
	var ragdoll: MannequinRagdoll = MannequinRagdoll.new()
	ragdoll.name = node_name

	var model_root: Node3D = Node3D.new()
	model_root.name = "MannequinModel"
	var skel: Skeleton3D = build_skeleton(MANNEQUIN_BONES)
	model_root.add_child(skel)
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "MannequinMesh"
	mesh_inst.mesh = CapsuleMesh.new()
	skel.add_child(mesh_inst)
	ragdoll.add_child(model_root)

	var health: HealthComponent = HealthComponent.new()
	health.name = "HealthComponent"
	health.max_health = 100
	health.current_health = 100
	ragdoll.add_child(health)
	ragdoll.health_component = health
	return ragdoll


## Builds a headless [DropLadder] with upper/lower meshes, [StaticBody3D], and [Ladder] trigger.
static func build_drop_ladder(node_name: String = "DropLadder") -> DropLadder:
	var ladder: DropLadder = DropLadder.new()
	ladder.name = node_name
	ladder.drop_duration = 0.05
	ladder.retract_duration = 0.05

	var mesh_root: Node3D = Node3D.new()
	mesh_root.name = "LadderMesh"
	var upper: MeshInstance3D = MeshInstance3D.new()
	upper.name = "UpperSection"
	upper.mesh = BoxMesh.new()
	mesh_root.add_child(upper)
	var lower: MeshInstance3D = MeshInstance3D.new()
	lower.name = "LowerSection"
	lower.mesh = BoxMesh.new()
	mesh_root.add_child(lower)
	ladder.add_child(mesh_root)

	var lower_body: StaticBody3D = StaticBody3D.new()
	lower_body.name = "LowerBody"
	lower_body.position = Vector3(0.0, -1.25, 0.0)
	var lower_col: CollisionShape3D = CollisionShape3D.new()
	lower_col.shape = BoxShape3D.new()
	lower_body.add_child(lower_col)
	ladder.add_child(lower_body)

	var trigger: Ladder = Ladder.new()
	trigger.name = "LadderTrigger"
	var trig_col: CollisionShape3D = CollisionShape3D.new()
	trig_col.name = "CollisionShape3D"
	trig_col.shape = BoxShape3D.new()
	trigger.add_child(trig_col)
	ladder.add_child(trigger)
	return ladder


## Builds a headless [Dumpster] with body/lid meshes, wall colliders, interior area, and interact.
static func build_dumpster(node_name: String = "Dumpster") -> Dumpster:
	var dumpster: Dumpster = Dumpster.new()
	dumpster.name = node_name
	dumpster.swing_duration = 0.05

	var body_mesh: MeshInstance3D = MeshInstance3D.new()
	body_mesh.name = "Dumpster_Body"
	body_mesh.mesh = BoxMesh.new()
	dumpster.add_child(body_mesh)

	var front_col: StaticBody3D = StaticBody3D.new()
	front_col.name = "Dumpster_Col_Front"
	var front_shape: CollisionShape3D = CollisionShape3D.new()
	front_shape.shape = BoxShape3D.new()
	front_col.add_child(front_shape)
	body_mesh.add_child(front_col)

	var lid_mesh: MeshInstance3D = MeshInstance3D.new()
	lid_mesh.name = "Dumpster_Lid"
	lid_mesh.mesh = BoxMesh.new()
	body_mesh.add_child(lid_mesh)

	var lid_col: StaticBody3D = StaticBody3D.new()
	lid_col.name = "Dumpster_Col_Lid"
	var lid_shape: CollisionShape3D = CollisionShape3D.new()
	lid_shape.shape = BoxShape3D.new()
	lid_col.add_child(lid_shape)
	lid_mesh.add_child(lid_col)

	var interior: Area3D = Area3D.new()
	interior.name = "InteriorArea"
	interior.collision_layer = 0
	interior.collision_mask = CollisionLayers.MASK_PLAYER
	var int_shape: CollisionShape3D = CollisionShape3D.new()
	int_shape.shape = BoxShape3D.new()
	interior.add_child(int_shape)
	dumpster.add_child(interior)

	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	dumpster.add_child(interact_comp)
	return dumpster


## Builds a linked [RailMovingPlatform] and [HandWinch] pair for headless testing.
static func build_rail_winch_pair() -> Dictionary:
	var plat: RailMovingPlatform = RailMovingPlatform.new()
	plat.name = "RailMovingPlatform"
	plat.position = Vector3(0.0, 0.0, -17.0)
	plat.travel_offset = Vector3(0.0, 0.0, 20.0)
	plat.travel_duration = 0.5

	var plat_col: CollisionShape3D = CollisionShape3D.new()
	plat_col.shape = BoxShape3D.new()
	plat.add_child(plat_col)

	var anchor: Marker3D = Marker3D.new()
	anchor.name = "CableAnchor"
	plat.add_child(anchor)
	plat.cable_anchor = anchor

	var winch: HandWinch = HandWinch.new()
	winch.name = "HandWinch"
	winch.position = Vector3(0.0, 0.0, 5.0)
	winch.target_platform = plat

	var winch_col: CollisionShape3D = CollisionShape3D.new()
	winch_col.shape = BoxShape3D.new()
	winch.add_child(winch_col)

	var drum: Node3D = Node3D.new()
	drum.name = "WinchDrum"
	winch.add_child(drum)
	winch.drum_node = drum

	var crank: Node3D = Node3D.new()
	crank.name = "WinchCrank"
	winch.add_child(crank)
	winch.crank_node = crank

	var origin: Marker3D = Marker3D.new()
	origin.name = "CableOrigin"
	origin.position = Vector3(0.0, 0.8, 0.0)
	winch.add_child(origin)
	winch.cable_origin = origin

	var cable: MeshInstance3D = MeshInstance3D.new()
	cable.name = "CableMesh"
	cable.mesh = CylinderMesh.new()
	winch.add_child(cable)
	winch.cable_mesh = cable

	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	winch.add_child(interact_comp)
	winch.interact_component = interact_comp

	var highlight_comp: HighlightComponent = HighlightComponent.new()
	highlight_comp.name = "HighlightComponent"
	winch.add_child(highlight_comp)
	winch.highlight_component = highlight_comp

	var prompt: Label3D = Label3D.new()
	prompt.name = "PromptLabel"
	winch.add_child(prompt)
	winch.prompt_label = prompt

	return {"platform": plat, "winch": winch}


## Builds a headless [DannyCastScreen] with [SubViewport], [VideoStreamPlayer], and monitor mesh.
static func build_danny_cast_screen(node_name: String = "DannyCastScreen") -> DannyCastScreen:
	var screen: DannyCastScreen = DannyCastScreen.new()
	screen.name = node_name

	var vp: SubViewport = SubViewport.new()
	vp.name = "VideoViewport"
	vp.size = Vector2i(64, 64)
	var player: VideoStreamPlayer = VideoStreamPlayer.new()
	player.name = "Player"
	vp.add_child(player)
	screen.add_child(vp)

	var monitor: MeshInstance3D = MeshInstance3D.new()
	monitor.name = "MonitorMesh"
	monitor.mesh = QuadMesh.new()
	screen.add_child(monitor)

	var vis: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	vis.name = "VisibilityNotifier"
	screen.add_child(vis)
	return screen


## Builds a headless [DarkManVisuals] matching its expected rig, weapon socket, and hitbox tree.
static func build_dark_man_visuals(node_name: String = "DarkManVisuals") -> DarkManVisuals:
	var visuals: DarkManVisuals = DarkManVisuals.new()
	visuals.name = node_name

	var model: Node3D = Node3D.new()
	model.name = "DarkManModel"
	var rig: Node3D = Node3D.new()
	rig.name = "DarkManRig"
	var skel: Skeleton3D = build_skeleton(HUMANOID_BONES)

	var body_mesh: MeshInstance3D = MeshInstance3D.new()
	body_mesh.name = "DarkManBody"
	body_mesh.mesh = CapsuleMesh.new()
	skel.add_child(body_mesh)

	var hand_socket: BoneAttachment3D = BoneAttachment3D.new()
	hand_socket.name = "RightHandSocket"
	hand_socket.bone_name = "RightHand"

	var axe_root: Node3D = Node3D.new()
	axe_root.name = "FireAxe"
	var axe_mesh: MeshInstance3D = MeshInstance3D.new()
	axe_mesh.name = "FireAxeMesh"
	axe_mesh.mesh = BoxMesh.new()
	axe_root.add_child(axe_mesh)

	var hitbox: Area3D = Area3D.new()
	hitbox.name = "AxeHitbox"
	var hb_col: CollisionShape3D = CollisionShape3D.new()
	hb_col.shape = BoxShape3D.new()
	hitbox.add_child(hb_col)
	axe_root.add_child(hitbox)

	hand_socket.add_child(axe_root)
	skel.add_child(hand_socket)
	rig.add_child(skel)
	model.add_child(rig)

	var anim_player: AnimationPlayer = build_animation_player([DarkManVisuals.ANIM_IDLE_AXE])
	model.add_child(anim_player)
	visuals.add_child(model)
	return visuals


## Builds a headless gas stove [RigidBody3D] using [code]interactables/gas_stove.gd[/code].
static func build_gas_stove(node_name: String = "GasStove") -> RigidBody3D:
	var stove: RigidBody3D = RigidBody3D.new()
	stove.name = node_name
	stove.set_script(GAS_STOVE_SCRIPT)

	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "StoveMesh"
	mesh_inst.mesh = BoxMesh.new()
	stove.add_child(mesh_inst)
	return stove


## Builds a headless [InteractiveShelf] with a [BoxShape3D] collider.
static func build_interactive_shelf(node_name: String = "InteractiveShelf") -> InteractiveShelf:
	var shelf: InteractiveShelf = InteractiveShelf.new()
	shelf.name = node_name
	shelf.pushable = true
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	shelf.add_child(col)
	return shelf


## Builds a headless [ThrowableShelf] with a [BoxShape3D] collider.
static func build_throwable_shelf(node_name: String = "ThrowableShelf") -> ThrowableShelf:
	var shelf: ThrowableShelf = ThrowableShelf.new()
	shelf.name = node_name
	shelf.throwable = true
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	shelf.add_child(col)
	return shelf
