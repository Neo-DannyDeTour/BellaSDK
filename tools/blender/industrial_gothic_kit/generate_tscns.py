"""Generate Godot 4 .tscn StaticBody3D wrappers for industrial_gothic_kit GLBs."""

from __future__ import annotations

from pathlib import Path
import re

REPO_ROOT: Path = Path(__file__).resolve().parents[3]
KIT_DIR: Path = REPO_ROOT / "assets" / "models" / "industrial_gothic_kit"

MAT_PATHS: dict[str, str] = {
    "stone_wall": "res://assets/materials/stone_wall_masonry/stone_wall_masonry.tres",
    "stone_trim": "res://assets/materials/rustic_fieldstone_wall/rustic_fieldstone_wall.tres",
    "rusted_steel": "res://assets/materials/rusted_steel/rusted_steel.tres",
    "wrought_iron": "res://assets/materials/gothic_wrought_metal/gothic_wrought_metal.tres",
    "fence_metal": "res://assets/materials/fence_door_metal/fence_door_metal.tres",
    "conduit_metal": "res://assets/materials/painted_industrial_metal/painted_industrial_metal.tres",
    "grimy_glass": "res://assets/materials/factory_grimy_glass/factory_grimy_glass.tres",
}

# slug -> (root_name, [(mesh_node_name, mat_role)], [(box_name, size_xyz, pos_xyz)])
# Note: Blender (X, Y, Z) -> Godot (X, Z, -Y)
SPECS: dict[str, tuple[str, list[tuple[str, str]], list[tuple[str, tuple[float, float, float], tuple[float, float, float]]]]] = {
    "arch_open": (
        "ArchOpen",
        [("arch_open_wall", "stone_wall"), ("arch_open_trim", "stone_trim")],
        [
            ("PierLeft", (0.90, 4.0, 0.64), (-1.55, 2.0, 0.0)),
            ("PierRight", (0.90, 4.0, 0.64), (1.55, 2.0, 0.0)),
            ("LintelTop", (2.20, 1.0, 0.64), (0.0, 3.5, 0.0)),
        ],
    ),
    "arch_closed": (
        "ArchClosed",
        [("arch_closed_wall", "stone_wall"), ("arch_closed_trim", "stone_trim")],
        [("SolidWall", (4.0, 4.0, 0.64), (0.0, 2.0, 0.0))],
    ),
    "arch_closed_deep": (
        "ArchClosedDeep",
        [("arch_closed_deep_wall", "stone_wall"), ("arch_closed_deep_trim", "stone_trim")],
        [
            ("PierLeft", (0.90, 4.0, 1.80), (-1.55, 2.0, -0.54)),
            ("PierRight", (0.90, 4.0, 1.80), (1.55, 2.0, -0.54)),
            ("LintelTop", (2.20, 1.0, 1.80), (0.0, 3.5, -0.54)),
            ("ApseBack", (2.20, 3.0, 0.40), (0.0, 1.5, -1.24)),
            ("Plinth", (1.84, 0.40, 1.16), (0.0, 0.20, -0.42)),
        ],
    ),
    "wall_ribbed_4m": (
        "WallRibbed4m",
        [("wall_ribbed_4m_wall", "stone_wall"), ("wall_ribbed_4m_trim", "stone_trim")],
        [("WallBox", (4.0, 4.0, 0.72), (0.0, 2.0, 0.0))],
    ),
    "wall_ribbed_hole_4m": (
        "WallRibbedHole4m",
        [
            ("wall_ribbed_hole_4m_wall", "stone_wall"),
            ("wall_ribbed_hole_4m_trim", "stone_trim"),
            ("wall_ribbed_hole_4m_rebar", "rusted_steel"),
        ],
        [
            ("LeftBay", (1.48, 4.0, 0.72), (-1.26, 2.0, 0.0)),
            ("RightBay", (1.48, 4.0, 0.72), (1.26, 2.0, 0.0)),
            ("LowerSpandrel", (1.04, 0.95, 0.72), (0.0, 0.475, 0.0)),
            ("UpperSpandrel", (1.04, 1.25, 0.72), (0.0, 3.375, 0.0)),
            ("RebarGrate", (1.04, 1.80, 0.14), (0.0, 1.85, 0.0)),
        ],
    ),
    "wall_ribbed_alcove_4m": (
        "WallRibbedAlcove4m",
        [
            ("wall_ribbed_alcove_4m_wall", "stone_wall"),
            ("wall_ribbed_alcove_4m_trim", "stone_trim"),
            ("wall_ribbed_alcove_4m_louvers", "wrought_iron"),
        ],
        [("WallBox", (4.0, 4.0, 0.72), (0.0, 2.0, 0.0))],
    ),
    "pillar_ribbed_4m": (
        "PillarRibbed4m",
        [("pillar_ribbed_4m_core", "stone_wall"), ("pillar_ribbed_4m_trim", "stone_trim")],
        [("PillarBox", (1.0, 4.0, 1.0), (0.0, 2.0, 0.0))],
    ),
    "fence_transom_3m": (
        "FenceTransom3m",
        [("fence_transom_3m_frame", "wrought_iron"), ("fence_transom_3m_bars", "fence_metal")],
        [("TransomBox", (3.20, 1.60, 0.14), (0.0, 0.80, 0.0))],
    ),
    "fence_panel_3m": (
        "FencePanel3m",
        [("fence_panel_3m_frame", "wrought_iron"), ("fence_panel_3m_bars", "fence_metal")],
        [("PanelBox", (2.0, 3.0, 0.08), (0.0, 1.5, 0.0))],
    ),
    "fence_gate_3m": (
        "FenceGate3m",
        [("fence_gate_3m_frame", "wrought_iron"), ("fence_gate_3m_bars", "fence_metal")],
        [("GateBox", (2.0, 3.0, 0.08), (0.0, 1.5, 0.0))],
    ),
    "fence_post_3m": (
        "FencePost3m",
        [("fence_post_3m", "wrought_iron")],
        [("PostBox", (0.16, 3.05, 0.16), (0.0, 1.525, 0.0))],
    ),
    "tube_straight_2m": (
        "TubeStraight2m",
        [
            ("tube_straight_2m_body", "rusted_steel"),
            ("tube_straight_2m_hardware", "wrought_iron"),
            ("tube_straight_2m_conduit", "conduit_metal"),
        ],
        [("PipeBox", (2.0, 0.64, 0.78), (0.0, 0.0, -0.06))],
    ),
    "tube_straight_4m": (
        "TubeStraight4m",
        [
            ("tube_straight_4m_body", "rusted_steel"),
            ("tube_straight_4m_hardware", "wrought_iron"),
            ("tube_straight_4m_conduit", "conduit_metal"),
        ],
        [("PipeBox", (4.0, 0.64, 0.78), (0.0, 0.0, -0.06))],
    ),
    "tube_elbow_90": (
        "TubeElbow90",
        [
            ("tube_elbow_90_body", "rusted_steel"),
            ("tube_elbow_90_hardware", "wrought_iron"),
            ("tube_elbow_90_conduit", "conduit_metal"),
        ],
        [
            ("ArmX", (1.0, 0.64, 0.64), (-0.5, 0.0, -0.18)),
            ("ArmZ", (0.64, 0.64, 1.0), (-0.18, 0.0, -0.5)),
        ],
    ),
    "tube_t_junction": (
        "TubeTJunction",
        [
            ("tube_t_junction_body", "rusted_steel"),
            ("tube_t_junction_hardware", "wrought_iron"),
            ("tube_t_junction_conduit", "conduit_metal"),
        ],
        [
            ("MainRun", (2.0, 0.64, 0.64), (0.0, 0.0, 0.0)),
            ("BranchRun", (0.64, 0.64, 1.0), (0.0, 0.0, -0.5)),
        ],
    ),
    "tube_ceiling_hanger": (
        "TubeCeilingHanger",
        [("tube_ceiling_hanger", "wrought_iron")],
        [("HangerBox", (0.20, 1.08, 0.80), (0.0, 0.28, 0.0))],
    ),
    "ceiling_oculus": (
        "CeilingOculus",
        [
            ("ceiling_oculus_slab", "stone_wall"),
            ("ceiling_oculus_shaft", "stone_trim"),
            ("ceiling_oculus_curb", "wrought_iron"),
        ],
        [
            ("SlabWest", (0.80, 0.40, 4.0), (-1.60, 0.20, 0.0)),
            ("SlabEast", (0.80, 0.40, 4.0), (1.60, 0.20, 0.0)),
            ("SlabNorth", (2.40, 0.40, 0.80), (0.0, 0.20, -1.60)),
            ("SlabSouth", (2.40, 0.40, 0.80), (0.0, 0.20, 1.60)),
            ("ShaftWest", (0.22, 1.56, 2.76), (-1.30, 1.18, 0.0)),
            ("ShaftEast", (0.22, 1.56, 2.76), (1.30, 1.18, 0.0)),
            ("ShaftNorth", (2.76, 1.56, 0.22), (0.0, 1.18, -1.30)),
            ("ShaftSouth", (2.76, 1.56, 0.22), (0.0, 1.18, 1.30)),
        ],
    ),
    "glass_dome": (
        "GlassDome",
        [("glass_dome_frame", "wrought_iron"), ("glass_dome_panes", "grimy_glass")],
        [("DomeBox", (2.56, 1.40, 2.56), (0.0, 0.70, 0.0))],
    ),
}


def _read_uid(import_path: Path) -> str:
    text = import_path.read_text(encoding="utf-8")
    m = re.search(r'uid="(uid://[^"]+)"', text)
    return m.group(1) if m else ""


def _read_tres_uid(res_path: str) -> str:
    disk_path = REPO_ROOT / res_path.replace("res://", "")
    text = disk_path.read_text(encoding="utf-8")
    m = re.search(r'uid="(uid://[^"]+)"', text)
    return m.group(1) if m else ""


def main() -> None:
    for slug, (root_name, meshes, boxes) in SPECS.items():
        glb_res = f"res://assets/models/industrial_gothic_kit/{slug}.glb"
        glb_uid = _read_uid(KIT_DIR / f"{slug}.glb.import")
        uid_attr = f' uid="{glb_uid}"' if glb_uid else ""

        # Deduplicate materials used
        roles = list(dict.fromkeys(role for _, role in meshes))
        load_steps = 2 + len(roles) + len(boxes)

        lines: list[str] = [f"[gd_scene load_steps={load_steps} format=3]", ""]
        lines.append(f'[ext_resource type="PackedScene"{uid_attr} path="{glb_res}" id="1_model"]')

        role_ids: dict[str, str] = {}
        for idx, role in enumerate(roles, start=2):
            m_path = MAT_PATHS[role]
            m_uid = _read_tres_uid(m_path)
            m_uid_attr = f' uid="{m_uid}"' if m_uid else ""
            rid = f"{idx}_{role}"
            role_ids[role] = rid
            lines.append(f'[ext_resource type="Material"{m_uid_attr} path="{m_path}" id="{rid}"]')

        lines.append("")
        for bname, (sx, sy, sz), _ in boxes:
            lines.append(f'[sub_resource type="BoxShape3D" id="BoxShape3D_{bname}"]')
            lines.append(f"size = Vector3({sx}, {sy}, {sz})")
            lines.append("")

        lines.append(f'[node name="{root_name}" type="StaticBody3D"]')
        lines.append("collision_layer = 1")
        lines.append("collision_mask = 0")
        lines.append("")
        lines.append('[node name="Model" parent="." instance=ExtResource("1_model")]')
        lines.append("")

        for mesh_node, role in meshes:
            lines.append(f'[node name="{mesh_node}" parent="Model" index="0"]')
            lines.append(f'material_override = ExtResource("{role_ids[role]}")')
            lines.append("")

        for bname, _, (px, py, pz) in boxes:
            lines.append(f'[node name="Col{bname}" type="CollisionShape3D" parent="."]')
            if (px, py, pz) != (0.0, 0.0, 0.0):
                lines.append(f"transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {px}, {py}, {pz})")
            lines.append(f'shape = SubResource("BoxShape3D_{bname}")')
            lines.append("")

        lines.append('[editable path="Model"]')

        out_tscn = KIT_DIR / f"{slug}.tscn"
        out_tscn.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"[TSCN] Wrote {out_tscn.name}")


if __name__ == "__main__":
    main()
