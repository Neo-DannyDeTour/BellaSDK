#!/usr/bin/env python3
"""Generate MkDocs API reference documentation for BellaSDK.

This script replaces the legacy inline workflow scraper with a deterministic,
indentation-aware two-pass generator that:

1. Parses ``[autoload]`` entries from ``project.godot`` (resolving ``res://``,
   ``uid://`` via ``.uid`` sidecars and ``.tscn`` headers, and root
   ``ExtResource`` scripts on scene-backed autoloads).
2. Discovers all non-test BellaSDK ``class_name`` scripts plus explicitly
   allowlisted first-party creator addons.
3. Parses only top-level (column-0) GDScript declarations (enums, constants,
   signals, properties, and methods), ignoring indented local variables and
   inner-class members.
4. Resolves ``[ClassName]`` BBCode tags, ``extends`` clauses, and property
   types using a complete symbol table: internal relative ``.md`` links for
   SDK/autoload/addon symbols, ``docs.godotengine.org`` links only for verified
   Godot 4 engine types, and inline code for unknown/local types.
5. Emits per-symbol Markdown pages under ``docs_md/``, a structured
   ``docs_md/index.md`` landing page, and a domain-grouped ``mkdocs.yml``.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
from pathlib import Path
import re
import shutil
import sys
from collections.abc import Iterable


GODOT_DOCS_BASE_URL = "https://docs.godotengine.org/en/stable/classes"
GUIDES_SUBDIR_NAME = "guides"
PLUGINS_SUBDIR_NAME = "plugins"
CURATED_ROOT_GUIDES: tuple[str, ...] = (
    "DIRECTORY_STRUCTURE.md",
    "CREATOR_TOOLS_SETUP.md",
)
STATIC_IMAGE_EXTENSIONS: frozenset[str] = frozenset(
    {".webp", ".png", ".jpg", ".jpeg", ".svg"}
)

FIRST_PARTY_ADDON_ALLOWLIST: tuple[str, ...] = (
    "detour_event_sequencer",
    "molotok",
)

ADDON_DISPLAY_NAMES: dict[str, str] = {
    "detour_event_sequencer": "DeTour Event Sequencer",
    "molotok": "Molotok",
}

ADDON_DESCRIPTIONS: dict[str, str] = {
    "detour_event_sequencer": (
        "Visual event sequencing, trigger conditions, and scripted cutscene/encounter orchestration."
    ),
    "molotok": (
        "Modular asset placement, brush kitbashing, and level-design workflow utilities."
    ),
}

EXCLUDED_DIRS: frozenset[str] = frozenset(
    {
        ".git",
        ".github",
        ".godot",
        ".venv",
        "__pycache__",
        "build",
        "docs_md",
        "site",
        "test",
        "venv",
    }
)

DOMAIN_DEFINITIONS: list[tuple[str, str, str]] = [
    ("core", "Core", "Shared engine systems, utilities, pools, state machines, and data structures."),
    ("player", "Player", "First-person controller, movement states, cameras, and player systems."),
    ("weapons", "Weapons", "Weapon rigs, viewmodels, ballistics, and combat equipment."),
    ("enemies", "Enemies", "AI combatants, drones, turrets, and hostile actor controllers."),
    ("npcs", "NPCs", "Animated non-player characters, look-at rigs, and dialogue actors."),
    ("interactables", "Interactables", "Doors, buttons, levers, pickups, cables, valves, and physics props."),
    ("triggers", "Triggers", "Volumes, hazard fields, portals, and scripted arrival triggers."),
    ("environment", "Environment", "Weather, dynamic ocean, fog, lighting, signage, and world atmosphere."),
    ("world", "World", "World streaming, chunk management, and spatial partitioning."),
    ("levels", "Levels", "Level loaders, testbeds, and blockout scene controllers."),
    ("props", "Props", "Modular interactive and static world props."),
    ("scenes", "Scenes", "Standalone showcase and preview scene controllers."),
    ("ui", "UI", "HUDs, menus, focus management, accessibility overlays, and debug panels."),
    ("vfx", "VFX", "Visual effects, decals, impacts, smoke, blood, and particle systems."),
    ("tools", "Tools", "In-editor utilities, generators, and automated project scripts."),
]

DOMAIN_TITLE_BY_DIR: dict[str, str] = {d: title for d, title, _ in DOMAIN_DEFINITIONS}
DOMAIN_DESC_BY_DIR: dict[str, str] = {d: desc for d, _, desc in DOMAIN_DEFINITIONS}

# Curated set of verified Godot 4 built-in & engine classes that have valid pages
# at https://docs.godotengine.org/en/stable/classes/class_<lower>.html
GODOT_ENGINE_TYPES: frozenset[str] = frozenset(
    {
        # Primitive & built-in Variant types
        "bool",
        "int",
        "float",
        "AABB",
        "Array",
        "Basis",
        "Callable",
        "Color",
        "Dictionary",
        "NodePath",
        "PackedByteArray",
        "PackedColorArray",
        "PackedFloat32Array",
        "PackedFloat64Array",
        "PackedInt32Array",
        "PackedInt64Array",
        "PackedStringArray",
        "PackedVector2Array",
        "PackedVector3Array",
        "PackedVector4Array",
        "Plane",
        "Projection",
        "Quaternion",
        "RID",
        "Rect2",
        "Rect2i",
        "Signal",
        "String",
        "StringName",
        "Transform2D",
        "Transform3D",
        "Vector2",
        "Vector2i",
        "Vector3",
        "Vector3i",
        "Vector4",
        "Vector4i",
        # Core objects, servers, & resources
        "AStar2D",
        "AStar3D",
        "AStarGrid2D",
        "AudioServer",
        "ClassDB",
        "ConfigFile",
        "Crypto",
        "DirAccess",
        "DisplayServer",
        "Engine",
        "EngineDebugger",
        "FileAccess",
        "GDExtension",
        "GDScript",
        "HTTPRequest",
        "HashingContext",
        "Image",
        "ImageTexture",
        "Input",
        "InputEvent",
        "InputEventAction",
        "InputEventJoypadButton",
        "InputEventJoypadMotion",
        "InputEventKey",
        "InputEventMouse",
        "InputEventMouseButton",
        "InputEventMouseMotion",
        "InputEventScreenDrag",
        "InputEventScreenTouch",
        "InputMap",
        "JSON",
        "JavaClassWrapper",
        "Marshalls",
        "Mutex",
        "NavigationServer2D",
        "NavigationServer3D",
        "OS",
        "Object",
        "PackedScene",
        "PacketPeerUDP",
        "Performance",
        "PhysicsDirectBodyState2D",
        "PhysicsDirectBodyState3D",
        "PhysicsDirectSpaceState2D",
        "PhysicsDirectSpaceState3D",
        "PhysicsMaterial",
        "PhysicsPointQueryParameters2D",
        "PhysicsPointQueryParameters3D",
        "PhysicsRayQueryParameters2D",
        "PhysicsRayQueryParameters3D",
        "PhysicsServer2D",
        "PhysicsServer3D",
        "PhysicsShapeQueryParameters2D",
        "PhysicsShapeQueryParameters3D",
        "PhysicsTestMotionParameters2D",
        "PhysicsTestMotionParameters3D",
        "PhysicsTestMotionResult2D",
        "PhysicsTestMotionResult3D",
        "ProjectSettings",
        "RandomNumberGenerator",
        "RefCounted",
        "RegEx",
        "RegExMatch",
        "RenderingDevice",
        "RenderingServer",
        "Resource",
        "ResourceLoader",
        "ResourceSaver",
        "SceneTree",
        "SceneTreeTimer",
        "Script",
        "Semaphore",
        "StreamPeerTCP",
        "TCPServer",
        "Theme",
        "ThemeDB",
        "Thread",
        "Time",
        "TranslationServer",
        "Tween",
        "MethodTweener",
        "PropertyTweener",
        "CallbackTweener",
        "IntervalTweener",
        "SubtweenTweener",
        "UndoRedo",
        "WeakRef",
        "WebSocketPeer",
        "WorkerThreadPool",
        "XMLParser",
        "ZIPPacker",
        "ZIPReader",
        # Scene nodes (general & 2D)
        "Node",
        "Node2D",
        "AnimatedSprite2D",
        "Area2D",
        "Bone2D",
        "Camera2D",
        "CanvasItem",
        "CanvasLayer",
        "CanvasModulate",
        "CharacterBody2D",
        "CollisionObject2D",
        "CollisionPolygon2D",
        "CollisionShape2D",
        "GPUParticles2D",
        "Line2D",
        "Marker2D",
        "NavigationAgent2D",
        "Path2D",
        "PathFollow2D",
        "Polygon2D",
        "RayCast2D",
        "RigidBody2D",
        "Skeleton2D",
        "Sprite2D",
        "StaticBody2D",
        "Timer",
        "Viewport",
        "SubViewport",
        "Window",
        "World2D",
        "World3D",
        # 3D nodes, physics, meshes, & lighting
        "Node3D",
        "AnimatableBody3D",
        "Area3D",
        "AudioListener3D",
        "AudioStreamPlayer",
        "AudioStreamPlayer2D",
        "AudioStreamPlayer3D",
        "BoneAttachment3D",
        "CSGBox3D",
        "CSGCombiner3D",
        "CSGCylinder3D",
        "CSGMesh3D",
        "CSGPolygon3D",
        "CSGPrimitive3D",
        "CSGShape3D",
        "CSGSphere3D",
        "CSGTorus3D",
        "Camera3D",
        "CameraAttributes",
        "CameraAttributesPhysical",
        "CameraAttributesPractical",
        "CharacterBody3D",
        "CollisionObject3D",
        "CollisionPolygon3D",
        "CollisionShape3D",
        "ConeTwistJoint3D",
        "Decal",
        "DirectionalLight3D",
        "FogVolume",
        "GPUParticles3D",
        "GPUParticlesAttractorBox3D",
        "GPUParticlesAttractorSphere3D",
        "GPUParticlesCollisionBox3D",
        "GPUParticlesCollisionHeightField3D",
        "GPUParticlesCollisionSDF3D",
        "Generic6DOFJoint3D",
        "GeometryInstance3D",
        "GridMap",
        "HingeJoint3D",
        "ImporterMeshInstance3D",
        "Joint3D",
        "KinematicCollision2D",
        "KinematicCollision3D",
        "Label3D",
        "Light3D",
        "LightmapGI",
        "LookAtModifier3D",
        "Marker3D",
        "MeshInstance3D",
        "MultiMeshInstance3D",
        "NavigationAgent3D",
        "NavigationLink3D",
        "NavigationObstacle3D",
        "NavigationRegion3D",
        "OccluderInstance3D",
        "OmniLight3D",
        "Path3D",
        "PathFollow3D",
        "PhysicalBone3D",
        "PhysicalBoneSimulator3D",
        "PhysicsBody2D",
        "PhysicsBody3D",
        "PinJoint3D",
        "RayCast3D",
        "ReflectionProbe",
        "RigidBody3D",
        "ShapeCast3D",
        "Skeleton3D",
        "SkeletonIK3D",
        "SkeletonModifier3D",
        "SliderJoint3D",
        "SoftBody3D",
        "SpotLight3D",
        "SpringArm3D",
        "Sprite3D",
        "SpriteBase3D",
        "StaticBody3D",
        "TwoBoneIK3D",
        "VehicleBody3D",
        "VehicleWheel3D",
        "VisibleOnScreenEnabler3D",
        "VisibleOnScreenNotifier3D",
        "VisualInstance3D",
        "VoxelGI",
        "WorldEnvironment",
        # Meshes, shapes, materials, textures, shaders, environment
        "ArrayMesh",
        "AtlasTexture",
        "BaseMaterial3D",
        "BoxMesh",
        "BoxShape3D",
        "CapsuleMesh",
        "CapsuleShape3D",
        "Compositor",
        "CompositorEffect",
        "ConcavePolygonShape3D",
        "ConvexPolygonShape3D",
        "Curve",
        "Curve2D",
        "Curve3D",
        "CurveTexture",
        "CylinderMesh",
        "CylinderShape3D",
        "Environment",
        "FastNoiseLite",
        "FogMaterial",
        "Font",
        "FontFile",
        "Gradient",
        "GradientTexture1D",
        "GradientTexture2D",
        "HeightMapShape3D",
        "ImmediateMesh",
        "Material",
        "Mesh",
        "MeshDataTool",
        "MeshLibrary",
        "MultiMesh",
        "Noise",
        "NoiseTexture2D",
        "ORMMaterial3D",
        "ParticleProcessMaterial",
        "PlaneMesh",
        "PointMesh",
        "PrimitiveMesh",
        "PrismMesh",
        "QuadMesh",
        "RibbonTrailMesh",
        "Shader",
        "ShaderInclude",
        "ShaderMaterial",
        "Shape2D",
        "Shape3D",
        "SkeletonProfileHumanoid",
        "Sky",
        "SphereMesh",
        "SphereShape3D",
        "StandardMaterial3D",
        "StyleBox",
        "StyleBoxEmpty",
        "StyleBoxFlat",
        "StyleBoxLine",
        "StyleBoxTexture",
        "SurfaceTool",
        "TextMesh",
        "Texture",
        "Texture2D",
        "Texture2DArray",
        "Texture2DArrayRD",
        "Texture3D",
        "TorusMesh",
        "TriangleMesh",
        "TubeTrailMesh",
        "ViewportTexture",
        "VisualShader",
        # Animation & Audio
        "Animation",
        "AnimationLibrary",
        "AnimationNode",
        "AnimationNodeAdd2",
        "AnimationNodeAdd3",
        "AnimationNodeAnimation",
        "AnimationNodeBlend2",
        "AnimationNodeBlend3",
        "AnimationNodeBlendSpace1D",
        "AnimationNodeBlendSpace2D",
        "AnimationNodeBlendTree",
        "AnimationNodeOneShot",
        "AnimationNodeStateMachine",
        "AnimationNodeStateMachinePlayback",
        "AnimationNodeTimeScale",
        "AnimationPlayer",
        "AnimationTree",
        "AudioBusLayout",
        "AudioEffect",
        "AudioEffectInstance",
        "AudioEffectSpectrumAnalyzer",
        "AudioEffectSpectrumAnalyzerInstance",
        "AudioEffectStereoEnhance",
        "AudioStream",
        "AudioStreamGenerator",
        "AudioStreamInteractive",
        "AudioStreamMP3",
        "AudioStreamOggVorbis",
        "AudioStreamPlayback",
        "AudioStreamPlaylist",
        "AudioStreamPolyphonic",
        "AudioStreamRandomizer",
        "AudioStreamSynchronized",
        "AudioStreamWAV",
        # UI / Control nodes
        "AcceptDialog",
        "AspectRatioContainer",
        "BackBufferCopy",
        "BaseButton",
        "BoxContainer",
        "Button",
        "ButtonGroup",
        "CenterContainer",
        "CheckBox",
        "CheckButton",
        "CodeEdit",
        "ColorPicker",
        "ColorPickerButton",
        "ColorRect",
        "ConfirmationDialog",
        "Container",
        "Control",
        "FileDialog",
        "FlowContainer",
        "GraphEdit",
        "GraphNode",
        "GridContainer",
        "HBoxContainer",
        "HFlowContainer",
        "HScrollBar",
        "HSeparator",
        "HSlider",
        "HSplitContainer",
        "ItemList",
        "Label",
        "LineEdit",
        "LinkButton",
        "MarginContainer",
        "MenuBar",
        "MenuButton",
        "NinePatchRect",
        "OptionButton",
        "Panel",
        "PanelContainer",
        "Popup",
        "PopupMenu",
        "PopupPanel",
        "ProgressBar",
        "Range",
        "ReferenceRect",
        "RichTextLabel",
        "ScrollBar",
        "ScrollContainer",
        "Separator",
        "Slider",
        "SpinBox",
        "SplitContainer",
        "SubViewportContainer",
        "TabBar",
        "TabContainer",
        "TextEdit",
        "TextureButton",
        "TextureProgressBar",
        "TextureRect",
        "Tree",
        "TreeItem",
        "VBoxContainer",
        "VFlowContainer",
        "VScrollBar",
        "VSeparator",
        "VSlider",
        "VSplitContainer",
        "VideoStream",
        "VideoStreamPlayer",
        # Editor classes
        "EditorExportPlugin",
        "EditorFileSystem",
        "EditorImportPlugin",
        "EditorInspectorPlugin",
        "EditorInterface",
        "EditorNode3DGizmo",
        "EditorNode3DGizmoPlugin",
        "EditorPlugin",
        "EditorProperty",
        "EditorResourcePreview",
        "EditorSceneFormatImporter",
        "EditorScenePostImport",
        "EditorScript",
        "EditorSelection",
        "EditorUndoRedoManager",
        "EditorVCSInterface",
    }
)


@dataclass
class AutoloadEntry:
    """Represents a singleton registered under ``[autoload]`` in ``project.godot``."""

    name: str
    raw_ref: str
    target_path: Path | None
    script_path: Path | None
    scene_path: Path | None = None


@dataclass
class EnumDecl:
    name: str
    values: str
    doc: list[str] = field(default_factory=list)


@dataclass
class ConstDecl:
    name: str
    type_name: str
    value: str
    doc: list[str] = field(default_factory=list)


@dataclass
class SignalDecl:
    signature: str
    doc: list[str] = field(default_factory=list)


@dataclass
class PropertyDecl:
    name: str
    type_name: str
    doc: list[str] = field(default_factory=list)


@dataclass
class MethodDecl:
    signature: str
    is_static: bool = False
    doc: list[str] = field(default_factory=list)


@dataclass
class ClassDoc:
    """Parsed documentation record for a BellaSDK class, autoload, or addon script."""

    name: str
    script_rel_path: str
    extends: str = "RefCounted"
    class_name_alias: str | None = None
    is_autoload: bool = False
    autoload_scene_rel_path: str | None = None
    category: str = "core"  # "autoload", "addon:<name>", or top-level domain dir
    class_doc: list[str] = field(default_factory=list)
    enums: list[EnumDecl] = field(default_factory=list)
    constants: list[ConstDecl] = field(default_factory=list)
    signals: list[SignalDecl] = field(default_factory=list)
    properties: list[PropertyDecl] = field(default_factory=list)
    methods: list[MethodDecl] = field(default_factory=list)

    @property
    def md_filename(self) -> str:
        return f"{self.name}.md"


def build_uid_map(project_root: Path) -> dict[str, Path]:
    """Build a mapping from ``uid://...`` strings to absolute file paths.

    Scans:
    - ``*.uid`` sidecar files (e.g., ``core/events.gd.uid`` -> ``core/events.gd``)
    - ``[gd_scene ... uid="uid://..."]`` headers in ``*.tscn`` files
    """
    uid_map: dict[str, Path] = {}
    for path in project_root.rglob("*"):
        if any(part in EXCLUDED_DIRS for part in path.relative_to(project_root).parts):
            continue
        if not path.is_file():
            continue
        if path.suffix == ".uid":
            try:
                uid_value = path.read_text(encoding="utf-8", errors="ignore").strip()
            except OSError:
                continue
            if uid_value.startswith("uid://"):
                uid_map[uid_value] = path.with_suffix("")
        elif path.suffix == ".tscn":
            try:
                with path.open("r", encoding="utf-8", errors="ignore") as handle:
                    first_line = handle.readline()
            except OSError:
                continue
            match = re.search(r'uid="(uid://[^"]+)"', first_line)
            if match:
                uid_map[match.group(1)] = path
    return uid_map


def resolve_tscn_root_script(
    tscn_path: Path,
    project_root: Path,
    uid_map: dict[str, Path] | None = None,
) -> Path | None:
    """Resolve the script attached to the root node of a ``.tscn`` scene."""
    if not tscn_path.is_file():
        return None
    text = tscn_path.read_text(encoding="utf-8", errors="ignore")

    ext_resources: dict[str, tuple[str | None, str | None]] = {}
    for match in re.finditer(r"\[ext_resource([^\]]+)\]", text):
        attrs = match.group(1)
        id_match = re.search(r'\bid="([^"]+)"', attrs)
        if not id_match:
            continue
        path_match = re.search(r'\bpath="([^"]+)"', attrs)
        uid_match = re.search(r'\buid="(uid://[^"]+)"', attrs)
        ext_resources[id_match.group(1)] = (
            path_match.group(1) if path_match else None,
            uid_match.group(1) if uid_match else None,
        )

    root_node_match = re.search(r"\[node\s+[^\]]+\](.*?)(?=\n\[|\Z)", text, re.DOTALL)
    if not root_node_match:
        return None

    script_match = re.search(
        r'script\s*=\s*ExtResource\(\s*"([^"]+)"\s*\)',
        root_node_match.group(1),
    )
    if not script_match:
        return None

    res_id = script_match.group(1)
    if res_id not in ext_resources:
        return None

    res_path, res_uid = ext_resources[res_id]
    if res_path and res_path.startswith("res://"):
        candidate = project_root / res_path[len("res://") :]
        if candidate.is_file():
            return candidate
    if res_uid and uid_map and res_uid in uid_map:
        candidate = uid_map[res_uid]
        if candidate.is_file():
            return candidate
    return None


def parse_autoloads(
    project_root: Path,
    uid_map: dict[str, Path] | None = None,
) -> list[AutoloadEntry]:
    """Parse ``[autoload]`` entries from ``project.godot`` and resolve scripts."""
    project_file = project_root / "project.godot"
    if not project_file.is_file():
        return []

    if uid_map is None:
        uid_map = build_uid_map(project_root)

    entries: list[AutoloadEntry] = []
    in_autoload = False
    for raw_line in project_file.read_text(encoding="utf-8", errors="ignore").splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith(";"):
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            in_autoload = stripped == "[autoload]"
            continue
        if not in_autoload or "=" not in stripped:
            continue

        name_part, value_part = stripped.split("=", 1)
        name = name_part.strip()
        raw_ref = value_part.strip().strip('"').lstrip("*")

        target_path: Path | None = None
        if raw_ref.startswith("res://"):
            target_path = project_root / raw_ref[len("res://") :]
        elif raw_ref.startswith("uid://"):
            target_path = uid_map.get(raw_ref)

        script_path: Path | None = None
        scene_path: Path | None = None
        if target_path is not None:
            if target_path.suffix == ".tscn":
                scene_path = target_path
                script_path = resolve_tscn_root_script(target_path, project_root, uid_map)
            elif target_path.suffix == ".gd":
                script_path = target_path

        entries.append(
            AutoloadEntry(
                name=name,
                raw_ref=raw_ref,
                target_path=target_path,
                script_path=script_path,
                scene_path=scene_path,
            )
        )
    return entries


def _is_top_level(line: str) -> bool:
    """Return True if ``line`` has no leading indentation."""
    return bool(line) and not line[0].isspace()


def _strip_inline_comment(text: str) -> str:
    """Strip a trailing ``#`` comment outside quoted strings."""
    in_quote: str | None = None
    escaped = False
    for idx, ch in enumerate(text):
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_quote is not None:
            escaped = True
            continue
        if in_quote is not None:
            if ch == in_quote:
                in_quote = None
            continue
        if ch in ('"', "'"):
            in_quote = ch
        elif ch == "#":
            return text[:idx].rstrip()
    return text.rstrip()


def _parse_var_declaration(stmt: str) -> tuple[str, str] | None:
    """Extract ``(name, type_name)`` from a top-level ``var`` statement."""
    cleaned = _strip_inline_comment(stmt)
    # Strip leading annotations on the same line (e.g., @export_range(0, 10) var foo: float = 1.0)
    var_match = re.search(
        r"\bvar\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*([^=]+?))?(?:\s*(?::=|=|:|$))",
        cleaned,
    )
    if not var_match:
        return None
    prop_name = var_match.group(1)
    raw_type = (var_match.group(2) or "").strip()
    if not raw_type:
        prop_type = "Variant"
    else:
        # Remove trailing setter/getter block start if present
        raw_type = raw_type.rstrip(":").strip()
        prop_type = raw_type if raw_type else "Variant"
    return prop_name, prop_type


def _parse_const_declaration(stmt: str) -> tuple[str, str, str] | None:
    """Extract ``(name, type_name, value)`` from a top-level ``const`` statement."""
    cleaned = _strip_inline_comment(stmt)
    match = re.match(
        r"^const\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*([^=]+?))?\s*(?::=|=)\s*(.+)$",
        cleaned,
    )
    if not match:
        return None
    name = match.group(1)
    type_name = (match.group(2) or "").strip()
    value = match.group(3).strip()
    return name, type_name, value


def parse_gdscript_file(
    script_path: Path,
    project_root: Path,
    *,
    autoload_name: str | None = None,
    autoload_scene_path: Path | None = None,
    category: str | None = None,
) -> ClassDoc | None:
    """Parse a GDScript file using indentation-aware top-level scope tracking.

    Returns ``None`` if the script is neither an autoload nor declares a
    top-level ``class_name``.
    """
    try:
        lines = script_path.read_text(encoding="utf-8", errors="ignore").splitlines()
    except OSError:
        return None

    declared_class_name: str | None = None
    extends_str = "RefCounted"

    for line in lines:
        if not _is_top_level(line):
            continue
        stripped = line.strip()
        cn_match = re.match(r"^class_name\s+([A-Za-z_][A-Za-z0-9_]*)", stripped)
        if cn_match and declared_class_name is None:
            declared_class_name = cn_match.group(1)
        ext_match = re.match(r'^extends\s+("[^"]+"|\'[^\']+\'|[A-Za-z_][A-Za-z0-9_\.]*)', stripped)
        if ext_match:
            extends_str = ext_match.group(1)

    if autoload_name is None and declared_class_name is None:
        return None

    symbol_name = autoload_name if autoload_name is not None else declared_class_name
    assert symbol_name is not None

    rel_path = script_path.relative_to(project_root).as_posix()
    scene_rel_path = (
        autoload_scene_path.relative_to(project_root).as_posix()
        if autoload_scene_path is not None
        else None
    )

    if category is None:
        if autoload_name is not None:
            category = "autoload"
        else:
            parts = script_path.relative_to(project_root).parts
            if parts[0] == "addons" and len(parts) >= 2:
                category = f"addon:{parts[1]}"
            else:
                category = parts[0]

    class_name_alias = (
        declared_class_name
        if autoload_name is not None
        and declared_class_name is not None
        and declared_class_name != autoload_name
        else None
    )

    doc = ClassDoc(
        name=symbol_name,
        script_rel_path=rel_path,
        extends=extends_str,
        class_name_alias=class_name_alias,
        is_autoload=autoload_name is not None,
        autoload_scene_rel_path=scene_rel_path,
        category=category,
    )

    current_doc: list[str] = []
    idx = 0
    total = len(lines)
    seen_first_member = False

    while idx < total:
        line = lines[idx]
        stripped = line.strip()

        # A blank line after leading ## comments (e.g. immediately after `extends`)
        # closes the class-level description block before member declarations begin.
        if not stripped:
            if current_doc and not doc.class_doc and not seen_first_member:
                doc.class_doc = list(current_doc)
                current_doc = []
            idx += 1
            continue

        # Ignore all indented lines (method bodies, inner class members, getter/setters)
        if not _is_top_level(line):
            idx += 1
            continue

        if stripped.startswith("##"):
            current_doc.append(stripped[2:].strip())
            idx += 1
            continue

        if stripped.startswith("#"):
            idx += 1
            continue

        # File-level directives
        if (
            stripped.startswith("@tool")
            or stripped.startswith("@icon")
            or stripped.startswith("class_name ")
            or stripped.startswith("extends ")
        ):
            if current_doc and not doc.class_doc and not seen_first_member:
                doc.class_doc = list(current_doc)
                current_doc = []
            idx += 1
            continue

        # Standalone top-level annotations (@export, @export_group, @onready, etc.)
        # Keep current_doc attached to the upcoming declaration if not inline with var/func.
        if stripped.startswith("@") and not re.search(r"\b(var|func|static\s+func)\b", stripped):
            if stripped.startswith(("@export_group", "@export_subgroup", "@export_category")):
                current_doc = []
            idx += 1
            continue

        seen_first_member = True

        # Inner class declaration — skip header (body is indented and skipped automatically)
        if re.match(r"^class\s+[A-Za-z_][A-Za-z0-9_]*", stripped):
            current_doc = []
            idx += 1
            continue

        # Signals
        if stripped.startswith("signal "):
            sig_match = re.match(r"^signal\s+([A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?)", stripped)
            if sig_match:
                doc.signals.append(SignalDecl(sig_match.group(1), list(current_doc)))
            current_doc = []
            idx += 1
            continue

        # Enums (single-line or multi-line)
        if re.match(r"^enum\b", stripped):
            enum_lines = [_strip_inline_comment(stripped)]
            open_braces = enum_lines[0].count("{") - enum_lines[0].count("}")
            while open_braces > 0 and idx + 1 < total:
                idx += 1
                next_cleaned = _strip_inline_comment(lines[idx].strip())
                if next_cleaned:
                    enum_lines.append(next_cleaned)
                    open_braces += next_cleaned.count("{") - next_cleaned.count("}")
            joined_enum = " ".join(enum_lines)
            enum_match = re.match(r"^enum\s*([A-Za-z_][A-Za-z0-9_]*)?\s*\{(.*)\}", joined_enum)
            if enum_match:
                e_name = enum_match.group(1) or "(anonymous)"
                e_vals = re.sub(r"\s+", " ", enum_match.group(2)).strip().rstrip(",")
                doc.enums.append(EnumDecl(e_name, e_vals, list(current_doc)))
            current_doc = []
            idx += 1
            continue

        # Constants
        if stripped.startswith("const "):
            parsed_const = _parse_const_declaration(stripped)
            if parsed_const is not None:
                c_name, c_type, c_val = parsed_const
                # Collapse multi-line const initializers cleanly
                doc.constants.append(ConstDecl(c_name, c_type, c_val, list(current_doc)))
            current_doc = []
            idx += 1
            continue

        # Top-level properties (var or @annotation ... var)
        if re.match(r"^(?:@\w+(?:\([^)]*\))?\s+)*var\s+", stripped):
            parsed_var = _parse_var_declaration(stripped)
            if parsed_var is not None:
                prop_name, prop_type = parsed_var
                doc.properties.append(PropertyDecl(prop_name, prop_type, list(current_doc)))
            current_doc = []
            idx += 1
            continue

        # Top-level methods (func or static func, including multi-line signatures)
        func_match = re.match(r"^(?:@\w+(?:\([^)]*\))?\s+)*(static\s+)?func\s+(.*)$", stripped)
        if func_match:
            is_static = bool(func_match.group(1))
            sig_parts = [_strip_inline_comment(func_match.group(2))]
            paren_depth = sig_parts[0].count("(") - sig_parts[0].count(")")
            while paren_depth > 0 and idx + 1 < total:
                idx += 1
                next_part = _strip_inline_comment(lines[idx].strip())
                if next_part:
                    sig_parts.append(next_part)
                    paren_depth += next_part.count("(") - next_part.count(")")
            raw_sig = " ".join(sig_parts)
            raw_sig = re.sub(r"\s+", " ", raw_sig).strip()
            raw_sig = re.sub(r"\(\s+", "(", raw_sig)
            raw_sig = re.sub(r",\s*\)", ")", raw_sig)
            raw_sig = re.sub(r"\s+\)", ")", raw_sig)
            raw_sig = re.sub(r"\s+,", ",", raw_sig)
            raw_sig = raw_sig.rstrip(":").strip()

            fname_match = re.match(r"^(_?[A-Za-z_][A-Za-z0-9_]*)", raw_sig)
            if fname_match:
                fname = fname_match.group(1)
                if not fname.startswith("_") or current_doc:
                    doc.methods.append(MethodDecl(raw_sig, is_static, list(current_doc)))
            current_doc = []
            idx += 1
            continue

        current_doc = []
        idx += 1

    return doc


def discover_and_parse(
    project_root: Path,
    addon_allowlist: Iterable[str] = FIRST_PARTY_ADDON_ALLOWLIST,
) -> tuple[list[ClassDoc], dict[str, str], dict[str, str]]:
    """Pass 1: Discover and parse all autoloads, SDK classes, and allowlisted addons.

    Returns:
        ``(class_docs, symbol_table, script_path_table)`` where:
        - ``symbol_table`` maps symbol name (and aliases) -> output ``.md`` filename
        - ``script_path_table`` maps repo-relative ``.gd`` path -> output ``.md`` filename
    """
    allowlist_set = set(addon_allowlist)
    uid_map = build_uid_map(project_root)
    autoload_entries = parse_autoloads(project_root, uid_map)

    class_docs: list[ClassDoc] = []
    symbol_table: dict[str, str] = {}
    script_path_table: dict[str, str] = {}
    documented_script_paths: set[Path] = set()

    # 1. Process autoload singletons first so they own their scripts
    for entry in autoload_entries:
        if entry.script_path is None or not entry.script_path.is_file():
            continue
        resolved_script = entry.script_path.resolve()
        parsed = parse_gdscript_file(
            entry.script_path,
            project_root,
            autoload_name=entry.name,
            autoload_scene_path=entry.scene_path,
            category="autoload",
        )
        if parsed is None:
            continue
        class_docs.append(parsed)
        documented_script_paths.add(resolved_script)
        symbol_table[parsed.name] = parsed.md_filename
        script_path_table[parsed.script_rel_path] = parsed.md_filename
        if parsed.class_name_alias:
            symbol_table[parsed.class_name_alias] = parsed.md_filename

    # 2. Walk repository for non-test SDK scripts and allowlisted first-party addons
    for gd_path in sorted(project_root.rglob("*.gd")):
        rel_parts = gd_path.relative_to(project_root).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        if rel_parts[0] == "addons":
            if len(rel_parts) < 2 or rel_parts[1] not in allowlist_set:
                continue
        if gd_path.resolve() in documented_script_paths:
            continue

        parsed = parse_gdscript_file(gd_path, project_root)
        if parsed is None:
            continue
        class_docs.append(parsed)
        documented_script_paths.add(gd_path.resolve())
        symbol_table[parsed.name] = parsed.md_filename
        script_path_table[parsed.script_rel_path] = parsed.md_filename

    return class_docs, symbol_table, script_path_table


def resolve_type_link(
    type_str: str,
    symbol_table: dict[str, str],
    *,
    script_path_table: dict[str, str] | None = None,
    current_script_rel_path: str | None = None,
) -> str:
    """Resolve a type name, generic type, or quoted script extends into Markdown.

    Resolution order:
    1. Quoted script path (e.g. ``"hf_editor_tool.gd"``) -> relative internal link
       if present in ``script_path_table``, else inline code.
    2. Generic container (e.g. ``Array[EventCondition]``, ``Dictionary[String, Node3D]``) ->
       recursively resolve container and inner argument(s).
    3. BellaSDK / autoload / allowlisted addon symbol -> relative ``[Name](Name.md)``.
    4. Verified Godot 4 engine type -> ``[Name](https://docs.godotengine.org/...)``.
    5. Unknown / local enum / inner class / ``Variant`` -> plain inline code `` `Name` ``.
    """
    cleaned = type_str.strip()
    if not cleaned or cleaned == "Variant":
        return "`Variant`"

    # Quoted relative or res:// extends path
    if (cleaned.startswith('"') and cleaned.endswith('"')) or (
        cleaned.startswith("'") and cleaned.endswith("'")
    ):
        inner_path = cleaned[1:-1]
        if script_path_table:
            candidate_rel: str | None = None
            if inner_path.startswith("res://"):
                candidate_rel = inner_path[len("res://") :]
            elif current_script_rel_path:
                parent_dir = Path(current_script_rel_path).parent
                candidate_rel = (parent_dir / inner_path).as_posix()
            if candidate_rel and candidate_rel in script_path_table:
                target_md = script_path_table[candidate_rel]
                target_name = Path(target_md).stem
                return f"[{target_name}]({target_md})"
        return f"`{inner_path}`"

    # Generic container types: Array[T], Dictionary[K, V]
    generic_match = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\[(.+)\]$", cleaned)
    if generic_match:
        outer = generic_match.group(1)
        inner_raw = generic_match.group(2)
        outer_md = resolve_type_link(
            outer,
            symbol_table,
            script_path_table=script_path_table,
            current_script_rel_path=current_script_rel_path,
        )
        inner_parts = [
            resolve_type_link(
                part.strip(),
                symbol_table,
                script_path_table=script_path_table,
                current_script_rel_path=current_script_rel_path,
            )
            for part in inner_raw.split(",")
        ]
        return f"{outer_md}[{', '.join(inner_parts)}]"

    if cleaned in symbol_table:
        return f"[{cleaned}]({symbol_table[cleaned]})"

    if cleaned in GODOT_ENGINE_TYPES:
        return f"[{cleaned}]({GODOT_DOCS_BASE_URL}/class_{cleaned.lower()}.html)"

    return f"`{cleaned}`"


def parse_bbcode(text: str, symbol_table: dict[str, str]) -> str:
    """Convert GDScript BBCode doc tags into Markdown with verified links."""
    # Member/symbol reference tags -> inline code
    text = re.sub(
        r"\[(method|signal|member|constant|enum)\s+([A-Za-z0-9_\.]+)\]",
        r"`\2`",
        text,
    )
    text = re.sub(r"\[param\s+([A-Za-z0-9_]+)\]", r"`\1`", text)

    # Formatting tags
    text = re.sub(r"\[b\](.*?)\[/b\]", r"**\1**", text, flags=re.DOTALL)
    text = re.sub(r"\[i\](.*?)\[/i\]", r"*\1*", text, flags=re.DOTALL)
    text = re.sub(r"\[code\](.*?)\[/code\]", r"`\1`", text, flags=re.DOTALL)
    text = re.sub(
        r"\[codeblock\](.*?)\[/codeblock\]",
        lambda m: f"\n```gdscript\n{m.group(1).strip()}\n```\n",
        text,
        flags=re.DOTALL,
    )
    text = re.sub(r"\[url=([^\]]+)\](.*?)\[/url\]", r"[\2](\1)", text, flags=re.DOTALL)

    # Resolve [ClassName] tags (ignore existing Markdown links [Text](url))
    def _replace_class(match: re.Match[str]) -> str:
        target = match.group(1)
        return resolve_type_link(target, symbol_table)

    return re.sub(r"\[([A-Z][A-Za-z0-9_]+)\](?!\()", _replace_class, text)


def sanitize_table_cell(text: str, symbol_table: dict[str, str]) -> str:
    """Render BBCode and escape characters that would break Markdown tables."""
    return parse_bbcode(text, symbol_table).replace("|", "\\|").replace("\n", " ").strip()


def _find_preview_image(name: str, docs_dir: Path) -> str | None:
    """Locate a pre-rendered 3D preview image in ``docs_md/images/previews/``.

    Returns a path relative to ``docs_dir`` (e.g. ``images/previews/Foo.png``)
    so ``mkdocs build --strict`` validates and rewrites the asset cleanly.
    """
    previews_dir = docs_dir / "images" / "previews"
    if not previews_dir.is_dir():
        return None
    exact_file = f"{name}.png"
    if (previews_dir / exact_file).is_file():
        return f"images/previews/{exact_file}"
    norm_file = f"{name.lower().replace('_', '')}.png"
    if (previews_dir / norm_file).is_file():
        return f"images/previews/{norm_file}"
    return None


def render_class_markdown(
    cls: ClassDoc,
    symbol_table: dict[str, str],
    script_path_table: dict[str, str],
    docs_dir: Path,
) -> str:
    """Pass 2: Render a single ``ClassDoc`` to Markdown."""
    ext_link = resolve_type_link(
        cls.extends,
        symbol_table,
        script_path_table=script_path_table,
        current_script_rel_path=cls.script_rel_path,
    )

    md_lines: list[str] = [f"# {cls.name}", ""]
    if cls.is_autoload:
        meta = f"**Autoload Singleton** · **Inherits:** {ext_link} · **Script:** `{cls.script_rel_path}`"
        if cls.autoload_scene_rel_path:
            meta += f" · **Scene:** `{cls.autoload_scene_rel_path}`"
        if cls.class_name_alias:
            meta += f" · **Class Name:** `{cls.class_name_alias}`"
        md_lines.append(meta)
    else:
        md_lines.append(f"**Inherits:** {ext_link} · **Script:** `{cls.script_rel_path}`")
    md_lines.append("")

    preview_rel = _find_preview_image(cls.name, docs_dir)
    if preview_rel:
        md_lines.append(f"![{cls.name} Preview]({preview_rel})")
        md_lines.append("")

    if cls.class_doc:
        md_lines.append("## Description")
        md_lines.append("")
        md_lines.append(parse_bbcode("\n\n".join(cls.class_doc), symbol_table))
        md_lines.append("")

    if cls.enums:
        md_lines.append("## Enumerations")
        md_lines.append("")
        md_lines.append("| Enum | Values | Description |")
        md_lines.append("|---|---|---|")
        for enum in cls.enums:
            vals = enum.values.replace("|", "\\|")
            desc = sanitize_table_cell(" ".join(enum.doc), symbol_table)
            md_lines.append(f"| **`{enum.name}`** | `{vals}` | {desc} |")
        md_lines.append("")

    if cls.constants:
        md_lines.append("## Constants")
        md_lines.append("")
        md_lines.append("| Constant | Type | Value | Description |")
        md_lines.append("|---|---|---|---|")
        for const in cls.constants:
            c_type = (
                resolve_type_link(
                    const.type_name,
                    symbol_table,
                    script_path_table=script_path_table,
                    current_script_rel_path=cls.script_rel_path,
                )
                if const.type_name
                else "`inferred`"
            )
            c_val = const.value.replace("|", "\\|").replace("`", "\\`")
            desc = sanitize_table_cell(" ".join(const.doc), symbol_table)
            md_lines.append(f"| **`{const.name}`** | {c_type} | `{c_val}` | {desc} |")
        md_lines.append("")

    if cls.signals:
        md_lines.append("## Signals")
        md_lines.append("")
        md_lines.append("| Signal | Description |")
        md_lines.append("|---|---|")
        for sig in cls.signals:
            desc = sanitize_table_cell(" ".join(sig.doc), symbol_table)
            md_lines.append(f"| **`signal {sig.signature}`** | {desc} |")
        md_lines.append("")

    if cls.properties:
        md_lines.append("## Properties")
        md_lines.append("")
        md_lines.append("| Property | Type | Description |")
        md_lines.append("|---|---|---|")
        for prop in cls.properties:
            p_type_link = resolve_type_link(
                prop.type_name,
                symbol_table,
                script_path_table=script_path_table,
                current_script_rel_path=cls.script_rel_path,
            )
            desc = sanitize_table_cell(" ".join(prop.doc), symbol_table)
            md_lines.append(f"| **`{prop.name}`** | {p_type_link} | {desc} |")
        md_lines.append("")

    if cls.methods:
        md_lines.append("## Methods")
        md_lines.append("")
        for method in cls.methods:
            prefix = "static func" if method.is_static else "func"
            md_lines.append(f"### `{prefix} {method.signature}`")
            md_lines.append("")
            if method.doc:
                md_lines.append(parse_bbcode("\n\n".join(method.doc), symbol_table))
            else:
                md_lines.append("*No description provided.*")
            md_lines.append("")

    return "\n".join(md_lines).rstrip() + "\n"


def _group_classes(
    class_docs: list[ClassDoc],
) -> tuple[list[ClassDoc], dict[str, list[ClassDoc]], dict[str, list[ClassDoc]]]:
    """Group parsed classes into autoloads, SDK domains, and first-party addons."""
    autoloads: list[ClassDoc] = []
    domains: dict[str, list[ClassDoc]] = {}
    addons: dict[str, list[ClassDoc]] = {}

    for cls in class_docs:
        if cls.is_autoload:
            autoloads.append(cls)
        elif cls.category.startswith("addon:"):
            addon_key = cls.category.split(":", 1)[1]
            addons.setdefault(addon_key, []).append(cls)
        else:
            domains.setdefault(cls.category, []).append(cls)

    autoloads.sort(key=lambda c: c.name.lower())
    for items in domains.values():
        items.sort(key=lambda c: c.name.lower())
    for items in addons.values():
        items.sort(key=lambda c: c.name.lower())

    return autoloads, domains, addons


@dataclass
class GuideDoc:
    """Curated creator guide copied from ``docs/`` into ``docs_md/guides/``."""

    title: str
    source_path: Path
    dest_rel_path: str
    summary: str = ""


@dataclass
class PluginOverviewDoc:
    """Overview README published from ``addons/<name>/README.md`` into ``docs_md/plugins/``."""

    addon_key: str
    title: str
    source_path: Path
    dest_rel_path: str
    summary: str = ""


def _extract_guide_metadata(md_path: Path) -> tuple[str, str]:
    """Extract the H1 title and first summary paragraph from a Markdown guide."""
    title = md_path.stem.replace("_", " ").replace("-", " ").title()
    summary = ""
    in_code_block = False
    for raw_line in md_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if line.startswith("```"):
            in_code_block = not in_code_block
            continue
        if in_code_block or not line or line == "---":
            continue
        if line.startswith("# ") and title == md_path.stem.replace("_", " ").replace("-", " ").title():
            title = line[2:].strip()
            continue
        if not line.startswith("#") and not line.startswith("|") and not line.startswith(">"):
            summary = line
            break
    return title, summary


def discover_guides(project_root: Path) -> list[GuideDoc]:
    """Discover curated creator guides under ``docs/guides/*.md`` and allowlisted root docs."""
    guides: list[GuideDoc] = []
    guides_root = project_root / "docs" / GUIDES_SUBDIR_NAME
    if guides_root.is_dir():
        for md_path in sorted(guides_root.glob("*.md"), key=lambda p: p.name.lower()):
            if not md_path.is_file():
                continue
            title, summary = _extract_guide_metadata(md_path)
            guides.append(
                GuideDoc(
                    title=title,
                    source_path=md_path,
                    dest_rel_path=f"{GUIDES_SUBDIR_NAME}/{md_path.name}",
                    summary=summary,
                )
            )

    docs_root = project_root / "docs"
    for filename in CURATED_ROOT_GUIDES:
        md_path = docs_root / filename
        if not md_path.is_file():
            continue
        title, summary = _extract_guide_metadata(md_path)
        guides.append(
            GuideDoc(
                title=title,
                source_path=md_path,
                dest_rel_path=f"{GUIDES_SUBDIR_NAME}/{md_path.name}",
                summary=summary,
            )
        )
    return guides


def render_guide_markdown(guide: GuideDoc, project_root: Path) -> str:
    """Render a curated guide Markdown file with links rewritten for ``docs_md/guides/``."""
    content = guide.source_path.read_text(encoding="utf-8")
    if guide.source_path.parent.resolve() == (project_root / "docs").resolve():
        content = content.replace("(guides/", "(")
        for addon_key in FIRST_PARTY_ADDON_ALLOWLIST:
            content = content.replace(
                f"(../addons/{addon_key}/README.md)",
                f"(../{PLUGINS_SUBDIR_NAME}/{addon_key}.md)",
            )
    return content


def discover_plugin_overviews(
    project_root: Path,
    addon_allowlist: Iterable[str] = FIRST_PARTY_ADDON_ALLOWLIST,
) -> list[PluginOverviewDoc]:
    """Discover overview READMEs for allowlisted first-party addons."""
    overviews: list[PluginOverviewDoc] = []
    for addon_key in sorted(set(addon_allowlist)):
        readme_path = project_root / "addons" / addon_key / "README.md"
        if not readme_path.is_file():
            continue
        title, summary = _extract_guide_metadata(readme_path)
        if not title:
            title = ADDON_DISPLAY_NAMES.get(addon_key, addon_key.replace("_", " ").title())
        overviews.append(
            PluginOverviewDoc(
                addon_key=addon_key,
                title=title,
                source_path=readme_path,
                dest_rel_path=f"{PLUGINS_SUBDIR_NAME}/{addon_key}.md",
                summary=summary or ADDON_DESCRIPTIONS.get(addon_key, ""),
            )
        )
    return overviews


def render_plugin_overview_markdown(
    overview: PluginOverviewDoc,
    addon_classes: list[ClassDoc],
    symbol_table: dict[str, str],
) -> str:
    """Render a plugin overview README with rewritten links and appended API class table."""
    content = overview.source_path.read_text(encoding="utf-8")
    content = content.replace("(../../docs/guides/", "(../guides/")
    content = content.replace("(../../docs/images/", "(../images/")
    lines: list[str] = [content.rstrip()]

    if addon_classes:
        plugin_symbol_table = {name: f"../{target}" for name, target in symbol_table.items()}
        lines.extend(
            [
                "",
                "## API Reference",
                "",
                "| Class | Script | Summary |",
                "|---|---|---|",
            ]
        )
        for cls in sorted(addon_classes, key=lambda c: c.name.lower()):
            summary = (
                sanitize_table_cell(cls.class_doc[0], plugin_symbol_table)
                if cls.class_doc
                else ""
            )
            lines.append(
                f"| [{cls.name}](../{cls.md_filename}) | `{cls.script_rel_path}` | {summary} |"
            )

    return "\n".join(lines).rstrip() + "\n"


def copy_static_doc_assets(project_root: Path, docs_dir: Path) -> dict[str, bool]:
    """Copy doc screenshots, brand logos, and extra CSS into ``docs_dir``.

    Preserves ``docs_dir/images/previews/`` generated by Godot CI previews.
    """
    images_out = docs_dir / "images"
    images_out.mkdir(parents=True, exist_ok=True)
    for existing in images_out.iterdir():
        if existing.is_file():
            existing.unlink()

    docs_images_src = project_root / "docs" / "images"
    if docs_images_src.is_dir():
        for src in sorted(docs_images_src.iterdir()):
            if src.is_file() and src.suffix.lower() in STATIC_IMAGE_EXTENSIONS:
                shutil.copy2(src, images_out / src.name)

    brand_dir = images_out / "brand"
    if brand_dir.is_dir():
        for existing in brand_dir.iterdir():
            if existing.is_file():
                existing.unlink()

    has_logo_svg = False
    logo_svg = project_root / "assets" / "Bella_SDK_Logo.svg"
    if logo_svg.is_file():
        brand_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(logo_svg, brand_dir / "Bella_SDK_Logo.svg")
        has_logo_svg = True

    has_favicon_png = False
    logo_png = project_root / "assets" / "Bella_SDK_Logo.png"
    if logo_png.is_file():
        brand_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(logo_png, brand_dir / "Bella_SDK_Logo.png")
        has_favicon_png = True

    css_dir = docs_dir / "stylesheets"
    css_dir.mkdir(parents=True, exist_ok=True)
    css_content = (
        ".bella-hero-logo {\n"
        "  display: block;\n"
        "  max-width: 420px;\n"
        "  width: 100%;\n"
        "  margin: 0 auto 1rem;\n"
        "}\n\n"
        ".md-typeset img:not(.twemoji):not(.bella-hero-logo) {\n"
        "  border-radius: 8px;\n"
        "  box-shadow: 0 4px 18px rgba(0, 0, 0, 0.28);\n"
        "}\n\n"
        ".md-typeset .grid.cards > ul > li img {\n"
        "  margin-top: 0.5rem;\n"
        "  width: 100%;\n"
        "  height: auto;\n"
        "}\n"
    )
    (css_dir / "extra.css").write_text(css_content, encoding="utf-8")

    return {"has_logo_svg": has_logo_svg, "has_favicon_png": has_favicon_png}


def render_index_markdown(
    class_docs: list[ClassDoc],
    symbol_table: dict[str, str],
    guides: list[GuideDoc] | None = None,
    plugins: list[PluginOverviewDoc] | None = None,
    docs_dir: Path | None = None,
    has_logo_svg: bool = False,
) -> str:
    """Render a structured ``docs_md/index.md`` landing page."""
    autoloads, domains, addons = _group_classes(class_docs)
    total_sdk = sum(len(v) for v in domains.values())
    total_addons = sum(len(v) for v in addons.values())
    guide_list = guides or []
    plugin_by_key = {p.addon_key: p for p in (plugins or [])}
    guide_paths = {g.dest_rel_path for g in guide_list}

    intro_bullets: list[str] = []
    if guide_list:
        intro_bullets.append(f"- **{len(guide_list)}** Creator Guides")
    intro_bullets.extend(
        [
            f"- **{len(autoloads)}** Autoload Singletons",
            f"- **{total_sdk}** Core & Gameplay SDK Classes across **{len(domains)}** domains",
            f"- **{total_addons}** First-Party Addon Classes across **{len(addons)}** editor modules",
        ]
    )

    lines: list[str] = []
    if has_logo_svg:
        lines.extend(
            [
                (
                    '<p align="center"><img src="images/brand/Bella_SDK_Logo.svg" '
                    'alt="BellaSDK Logo" class="bella-hero-logo"></p>'
                ),
                "",
            ]
        )

    lines.extend(
        [
            "# BellaSDK API Reference",
            "",
            (
                "Welcome to the **BellaSDK** API Reference — automatically generated from "
                "GDScript `##` documentation comments and `project.godot` autoload registrations."
            ),
            "",
            "\n".join(intro_bullets),
            "",
        ]
    )

    card_items: list[str] = []
    if "guides/level_building_quickstart.md" in guide_paths:
        card_items.append(
            "-   **Creator Quickstart**\n\n"
            "    ---\n\n"
            "    Build your first interactive level with Molotok brushes, 1 m prefabs, and triggers.\n\n"
            "    [:octicons-arrow-right-24: Open Quickstart](guides/level_building_quickstart.md)"
        )
    if "molotok" in plugin_by_key:
        molotok_img = ""
        if docs_dir is not None and (docs_dir / "images" / "molotok_editor_overview.webp").is_file():
            molotok_img = "\n\n    ![Molotok Editor](images/molotok_editor_overview.webp)"
        card_items.append(
            "-   **Molotok Level Editor**\n\n"
            "    ---\n\n"
            "    Source/Hammer-style B-Rep brush modeling, 1 m grid snapping, and visual prefab browser."
            f"{molotok_img}\n\n"
            f"    [:octicons-arrow-right-24: Explore Molotok]({plugin_by_key['molotok'].dest_rel_path})"
        )
    if "detour_event_sequencer" in plugin_by_key:
        detour_img = ""
        if docs_dir is not None and (docs_dir / "images" / "detour_sequencer_dock.webp").is_file():
            detour_img = "\n\n    ![DeTour Event Sequencer](images/detour_sequencer_dock.webp)"
        card_items.append(
            "-   **DeTour Event Sequencer**\n\n"
            "    ---\n\n"
            "    Hammer-style I/O trigger volumes, gate conditions, and 3D link gizmos."
            f"{detour_img}\n\n"
            f"    [:octicons-arrow-right-24: Explore DeTour]({plugin_by_key['detour_event_sequencer'].dest_rel_path})"
        )
    dir_link = (
        " · [Architecture](guides/DIRECTORY_STRUCTURE.md)"
        if "guides/DIRECTORY_STRUCTURE.md" in guide_paths
        else ""
    )
    card_items.append(
        "-   **GitHub & Full Assets**\n\n"
        "    ---\n\n"
        "    Source code, Godot 4.8 setup, and creator tools documentation.\n\n"
        f"    [:octicons-mark-github-16: GitHub](https://github.com/Neo-DannyDeTour/BellaSDK){dir_link}"
    )

    if card_items:
        lines.extend(
            [
                '<div class="grid cards" markdown>',
                "",
                "\n\n".join(card_items),
                "",
                "</div>",
                "",
            ]
        )

    if guide_list:
        lines.extend(
            [
                "## Creator Guides",
                "",
                "Step-by-step level-building tutorials and editor shortcut references:",
                "",
                "| Guide | Overview |",
                "|---|---|",
            ]
        )
        for guide in guide_list:
            overview = guide.summary.replace("|", "\\|") if guide.summary else ""
            lines.append(f"| [{guide.title}]({guide.dest_rel_path}) | {overview} |")
        lines.append("")

    if autoloads:
        lines.extend(
            [
                "## Autoload Singletons",
                "",
                "Global singletons registered in `project.godot` and accessible from any script:",
                "",
                "| Singleton | Script | Summary |",
                "|---|---|---|",
            ]
        )
        for cls in autoloads:
            summary = sanitize_table_cell(cls.class_doc[0], symbol_table) if cls.class_doc else ""
            lines.append(
                f"| [{cls.name}]({cls.md_filename}) | `{cls.script_rel_path}` | {summary} |"
            )
        lines.append("")

    if domains:
        lines.extend(
            [
                "## SDK Domains",
                "",
                "| Domain | Classes | Overview |",
                "|---|---|---|",
            ]
        )
        ordered_dirs = [d for d, _, _ in DOMAIN_DEFINITIONS if d in domains]
        extra_dirs = sorted(d for d in domains if d not in DOMAIN_TITLE_BY_DIR)
        for domain_dir in ordered_dirs + extra_dirs:
            items = domains[domain_dir]
            title = DOMAIN_TITLE_BY_DIR.get(domain_dir, domain_dir.replace("_", " ").title())
            desc = DOMAIN_DESC_BY_DIR.get(domain_dir, f"Classes under `{domain_dir}/`.")
            sample_links = ", ".join(f"[{c.name}]({c.md_filename})" for c in items[:3])
            if len(items) > 3:
                sample_links += ", …"
            lines.append(f"| **{title}** (`{domain_dir}/`) | {len(items)} | {desc} ({sample_links}) |")
        lines.append("")

    if addons:
        lines.extend(
            [
                "## First-Party Addons",
                "",
                "| Addon | Classes | Overview |",
                "|---|---|---|",
            ]
        )
        for addon_key in sorted(addons):
            items = addons[addon_key]
            title = ADDON_DISPLAY_NAMES.get(addon_key, addon_key.replace("_", " ").title())
            title_md = (
                f"[**{title}**]({plugin_by_key[addon_key].dest_rel_path})"
                if addon_key in plugin_by_key
                else f"**{title}**"
            )
            desc = ADDON_DESCRIPTIONS.get(addon_key, f"Classes under `addons/{addon_key}/`.")
            sample_links = ", ".join(f"[{c.name}]({c.md_filename})" for c in items[:3])
            if len(items) > 3:
                sample_links += ", …"
            lines.append(
                f"| {title_md} (`addons/{addon_key}/`) | {len(items)} | {desc} ({sample_links}) |"
            )
        lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def render_mkdocs_yml(
    class_docs: list[ClassDoc],
    docs_dir_name: str = "docs_md",
    site_dir_name: str = "site",
    guides: list[GuideDoc] | None = None,
    plugins: list[PluginOverviewDoc] | None = None,
    has_logo_svg: bool = False,
    has_favicon_png: bool = False,
) -> str:
    """Render a domain-grouped ``mkdocs.yml`` configuration."""
    autoloads, domains, addons = _group_classes(class_docs)
    guide_list = guides or []
    plugin_by_key = {p.addon_key: p for p in (plugins or [])}

    lines: list[str] = [
        "site_name: BellaSDK Documentation",
        "site_url: https://neo-dannydetour.github.io/BellaSDK/",
        "site_description: Modular open-source FPS prototyping and level-building SDK for Godot 4.8.",
        "repo_url: https://github.com/Neo-DannyDeTour/BellaSDK",
        "repo_name: Neo-DannyDeTour/BellaSDK",
        "theme:",
        "  name: material",
    ]
    if has_logo_svg:
        lines.append("  logo: images/brand/Bella_SDK_Logo.svg")
    if has_favicon_png:
        lines.append("  favicon: images/brand/Bella_SDK_Logo.png")

    lines.extend(
        [
            "  palette:",
            "    - media: '(prefers-color-scheme: dark)'",
            "      scheme: slate",
            "      primary: indigo",
            "      accent: amber",
            "      toggle:",
            "        icon: material/brightness-7",
            "        name: Switch to light mode",
            "    - media: '(prefers-color-scheme: light)'",
            "      scheme: default",
            "      primary: indigo",
            "      accent: amber",
            "      toggle:",
            "        icon: material/brightness-4",
            "        name: Switch to dark mode",
            "  features:",
            "    - navigation.tabs",
            "    - navigation.sections",
            "    - navigation.top",
            "    - search.suggest",
            "    - search.highlight",
            "    - content.code.copy",
            "markdown_extensions:",
            "  - admonition",
            "  - attr_list",
            "  - md_in_html",
            "  - pymdownx.details",
            "  - pymdownx.superfences",
            "  - pymdownx.tabbed:",
            "      alternate_style: true",
            "  - toc:",
            "      permalink: true",
            "extra_css:",
            "  - stylesheets/extra.css",
            "extra:",
            "  social:",
            "    - icon: fontawesome/brands/github",
            "      link: https://github.com/Neo-DannyDeTour/BellaSDK",
            "    - icon: fontawesome/brands/youtube",
            "      link: https://www.youtube.com/@DannyDeTour",
            f"docs_dir: {docs_dir_name}",
            f"site_dir: {site_dir_name}",
            "nav:",
            "  - Home: index.md",
        ]
    )

    if guide_list:
        lines.append("  - Guides:")
        for guide in guide_list:
            escaped_title = guide.title.replace("'", "''")
            lines.append(f"      - '{escaped_title}': {guide.dest_rel_path}")

    if addons:
        lines.append("  - Addons:")
        for addon_key in sorted(addons):
            title = ADDON_DISPLAY_NAMES.get(addon_key, addon_key.replace("_", " ").title())
            lines.append(f"      - {title}:")
            if addon_key in plugin_by_key:
                lines.append(f"          - 'Overview': {plugin_by_key[addon_key].dest_rel_path}")
            for cls in addons[addon_key]:
                lines.append(f"          - '{cls.name}': {cls.md_filename}")

    if autoloads:
        lines.append("  - Autoload Singletons:")
        for cls in autoloads:
            lines.append(f"      - '{cls.name}': {cls.md_filename}")

    ordered_dirs = [d for d, _, _ in DOMAIN_DEFINITIONS if d in domains]
    extra_dirs = sorted(d for d in domains if d not in DOMAIN_TITLE_BY_DIR)
    for domain_dir in ordered_dirs + extra_dirs:
        title = DOMAIN_TITLE_BY_DIR.get(domain_dir, domain_dir.replace("_", " ").title())
        lines.append(f"  - {title}:")
        for cls in domains[domain_dir]:
            lines.append(f"      - '{cls.name}': {cls.md_filename}")

    return "\n".join(lines) + "\n"


def generate_docs(
    project_root: Path,
    docs_dir: Path | None = None,
    mkdocs_path: Path | None = None,
    addon_allowlist: Iterable[str] = FIRST_PARTY_ADDON_ALLOWLIST,
) -> tuple[list[ClassDoc], dict[str, str]]:
    """Run the full two-pass documentation generation pipeline."""
    project_root = project_root.resolve()
    docs_dir = (docs_dir or (project_root / "docs_md")).resolve()
    mkdocs_path = (mkdocs_path or (project_root / "mkdocs.yml")).resolve()

    docs_dir.mkdir(parents=True, exist_ok=True)

    # Remove stale generated Markdown files while preserving docs_md/images/previews/
    for existing_md in docs_dir.glob("*.md"):
        existing_md.unlink()
    guides_out_dir = docs_dir / GUIDES_SUBDIR_NAME
    if guides_out_dir.is_dir():
        for existing_guide_md in guides_out_dir.glob("*.md"):
            existing_guide_md.unlink()
    plugins_out_dir = docs_dir / PLUGINS_SUBDIR_NAME
    if plugins_out_dir.is_dir():
        for existing_plugin_md in plugins_out_dir.glob("*.md"):
            existing_plugin_md.unlink()

    asset_flags = copy_static_doc_assets(project_root, docs_dir)

    class_docs, symbol_table, script_path_table = discover_and_parse(
        project_root,
        addon_allowlist=addon_allowlist,
    )
    guides = discover_guides(project_root)
    plugins = discover_plugin_overviews(project_root, addon_allowlist=addon_allowlist)

    if guides:
        guides_out_dir.mkdir(parents=True, exist_ok=True)
        for guide in guides:
            guide_md = render_guide_markdown(guide, project_root)
            (docs_dir / guide.dest_rel_path).write_text(guide_md, encoding="utf-8")

    _, _, addons = _group_classes(class_docs)
    if plugins:
        plugins_out_dir.mkdir(parents=True, exist_ok=True)
        for plugin in plugins:
            plugin_md = render_plugin_overview_markdown(
                plugin,
                addons.get(plugin.addon_key, []),
                symbol_table,
            )
            (docs_dir / plugin.dest_rel_path).write_text(plugin_md, encoding="utf-8")

    for cls in class_docs:
        md_content = render_class_markdown(cls, symbol_table, script_path_table, docs_dir)
        (docs_dir / cls.md_filename).write_text(md_content, encoding="utf-8")

    index_md = render_index_markdown(
        class_docs,
        symbol_table,
        guides=guides,
        plugins=plugins,
        docs_dir=docs_dir,
        has_logo_svg=asset_flags["has_logo_svg"],
    )
    (docs_dir / "index.md").write_text(index_md, encoding="utf-8")

    try:
        docs_dir_rel = docs_dir.relative_to(mkdocs_path.parent).as_posix()
    except ValueError:
        docs_dir_rel = str(docs_dir)

    mkdocs_yml = render_mkdocs_yml(
        class_docs,
        docs_dir_name=docs_dir_rel,
        guides=guides,
        plugins=plugins,
        has_logo_svg=asset_flags["has_logo_svg"],
        has_favicon_png=asset_flags["has_favicon_png"],
    )
    mkdocs_path.write_text(mkdocs_yml, encoding="utf-8")

    return class_docs, symbol_table


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate BellaSDK MkDocs API reference documentation."
    )
    parser.add_argument(
        "--project-root",
        type=Path,
        default=Path.cwd(),
        help="Path to the BellaSDK repository root (defaults to current working directory).",
    )
    parser.add_argument(
        "--docs-dir",
        type=Path,
        default=None,
        help="Output directory for generated Markdown files (defaults to <project-root>/docs_md).",
    )
    parser.add_argument(
        "--mkdocs-config",
        type=Path,
        default=None,
        help="Output path for mkdocs.yml (defaults to <project-root>/mkdocs.yml).",
    )
    args = parser.parse_args(argv)

    class_docs, _ = generate_docs(
        project_root=args.project_root,
        docs_dir=args.docs_dir,
        mkdocs_path=args.mkdocs_config,
    )
    autoload_count = sum(1 for c in class_docs if c.is_autoload)
    addon_count = sum(1 for c in class_docs if c.category.startswith("addon:"))
    sdk_count = len(class_docs) - autoload_count - addon_count
    print(
        f"Generated API docs: {len(class_docs)} pages "
        f"({autoload_count} autoloads, {sdk_count} SDK classes, {addon_count} addon classes)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
