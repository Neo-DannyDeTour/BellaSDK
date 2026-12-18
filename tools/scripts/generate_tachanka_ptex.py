#!/usr/bin/env python3
"""Generate editable Material Maker 1.8 .ptex graphs for the Tachanka PBR material pack."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, List, Tuple


def _grad(stops: List[Tuple[float, float, float, float]]) -> Dict[str, Any]:
    return {
        "interpolation": 1,
        "points": [
            {"a": 1.0, "b": b, "g": g, "pos": pos, "r": r}
            for pos, r, g, b in stops
        ],
        "type": "Gradient",
    }


def _grey_grad(v0: float, v1: float) -> Dict[str, Any]:
    return _grad([(0.0, v0, v0, v0), (1.0, v1, v1, v1)])


def _node(
    name: str,
    ntype: str,
    pos: Tuple[float, float],
    params: Dict[str, Any],
    seed: int = 1,
) -> Dict[str, Any]:
    return {
        "name": name,
        "node_position": {"x": pos[0], "y": pos[1]},
        "parameters": params,
        "seed_int": seed,
        "type": ntype,
    }


def _material_node(
    metallic: float = 1.0,
    roughness: float = 1.0,
    normal: float = 1.0,
    ao: float = 1.0,
    depth_scale: float = 0.04,
) -> Dict[str, Any]:
    return {
        "name": "Material",
        "node_position": {"x": 960, "y": 0},
        "parameters": {
            "albedo_color": {"a": 1, "b": 1, "g": 1, "r": 1, "type": "Color"},
            "ao": ao,
            "depth_scale": depth_scale,
            "emission_energy": 0,
            "flags_transparent": False,
            "metallic": metallic,
            "normal": normal,
            "roughness": roughness,
            "size": 11,
            "sss": 0,
        },
        "seed_int": 0,
        "type": "material",
    }


def _conn(src: str, sport: int, dst: str, dport: int) -> Dict[str, Any]:
    return {"from": src, "from_port": sport, "to": dst, "to_port": dport}


def _wrap_graph(name: str, nodes: List[Dict[str, Any]], conns: List[Dict[str, Any]]) -> Dict[str, Any]:
    return {
        "connections": conns,
        "label": "Graph",
        "name": name,
        "node_position": {"x": 0, "y": 0},
        "nodes": nodes,
        "parameters": {},
        "seed_int": 0,
        "shortdesc": name,
        "type": "graph",
    }


def build_tachanka_wood() -> Dict[str, Any]:
    """Weathered oak wood: straight fine fibers + gentle knots + matte roughness breakup."""
    nodes = [
        _material_node(metallic=1.0, roughness=1.0, normal=1.0, ao=1.0, depth_scale=0.03),
        # Macro weathering & sun-fade patches
        _node("fbm_macro", "fbm2", (-520, -240), {
            "folds": 0, "iterations": 4, "noise": 2, "offset": 0,
            "persistence": 0.52, "scale_x": 3, "scale_y": 3,
        }, seed=11),
        # Subtle low-amplitude warp so fibers stay mostly straight along planks
        _node("fbm_warp", "fbm2", (-760, 40), {
            "folds": 0, "iterations": 2, "noise": 2, "offset": 0.3,
            "persistence": 0.45, "scale_x": 3, "scale_y": 4,
        }, seed=17),
        # Fine stretched oak fibers along Y
        _node("fbm_grain", "fbm2", (-520, 40), {
            "folds": 0, "iterations": 5, "noise": 2, "offset": 0.1,
            "persistence": 0.56, "scale_x": 36, "scale_y": 2,
        }, seed=23),
        _node("warp_grain", "warp", (-260, 40), {"amount": 0.008, "eps": 0.05, "mode": 0}, seed=29),
        # Fine wood pores
        _node("fbm_micro", "fbm2", (-520, 260), {
            "folds": 0, "iterations": 3, "noise": 2, "offset": 0.7,
            "persistence": 0.5, "scale_x": 64, "scale_y": 8,
        }, seed=31),
        # Colorize weathered oak (0.14..0.42 linear = rich mid-dark aged oak)
        _node("col_grain", "colorize", (0, 40), {
            "gradient": _grad([
                (0.00, 0.12, 0.085, 0.055),
                (0.35, 0.22, 0.160, 0.105),
                (0.70, 0.33, 0.245, 0.165),
                (1.00, 0.43, 0.325, 0.220),
            ]),
        }),
        # Macro moisture / dust variation
        _node("col_stain", "colorize", (0, -240), {
            "gradient": _grad([
                (0.00, 0.52, 0.48, 0.44),
                (0.55, 0.80, 0.78, 0.75),
                (1.00, 1.00, 0.98, 0.95),
            ]),
        }),
        _node("blend_albedo", "blend2", (280, -80), {"amount1": 0.45, "blend_type1": 2}, seed=37),
        _node("blend_height", "blend2", (0, 240), {"amount1": 0.22, "blend_type1": 0}, seed=41),
        # Subtle analytical normal (0.18 -> clean tactile grain, zero noodle noise)
        _node("normal_wood", "normal_map2", (480, 220), {
            "buffer": 1, "param2": 0, "size": 11, "strength": 0.18,
        }),
        _node("ao_wood", "occlusion2", (480, 380), {
            "param0": 11, "param1": 14, "param2": 0.85, "param3": 1,
        }),
        _node("rough_map", "tones_map", (280, 120), {
            "in_max": 0.85, "in_min": 0.15, "out_max": 0.92, "out_min": 0.76,
        }),
        _node("metal_zero", "uniform_greyscale", (480, -220), {"color": 0.0}),
    ]
    conns = [
        _conn("fbm_grain", 0, "warp_grain", 0),
        _conn("fbm_warp", 0, "warp_grain", 1),
        _conn("warp_grain", 0, "col_grain", 0),
        _conn("fbm_macro", 0, "col_stain", 0),
        _conn("col_grain", 0, "blend_albedo", 0),
        _conn("col_stain", 0, "blend_albedo", 1),
        _conn("blend_albedo", 0, "Material", 0),
        _conn("metal_zero", 0, "Material", 1),
        _conn("warp_grain", 0, "blend_height", 0),
        _conn("fbm_micro", 0, "blend_height", 1),
        _conn("blend_height", 0, "rough_map", 0),
        _conn("rough_map", 0, "Material", 2),
        _conn("blend_height", 0, "normal_wood", 0),
        _conn("normal_wood", 0, "Material", 4),
        _conn("blend_height", 0, "ao_wood", 0),
        _conn("ao_wood", 0, "Material", 5),
        _conn("blend_height", 0, "Material", 6),
    ]
    return _wrap_graph("tachanka_wood", nodes, conns)


def build_tachanka_gunmetal() -> Dict[str, Any]:
    """Soviet dark olive-charcoal painted cast steel with subtle micro wear."""
    nodes = [
        _material_node(metallic=1.0, roughness=1.0, normal=1.0, ao=1.0, depth_scale=0.025),
        _node("fbm_macro", "fbm2", (-560, -220), {
            "folds": 0, "iterations": 4, "noise": 2, "offset": 0.2,
            "persistence": 0.55, "scale_x": 4, "scale_y": 4,
        }, seed=51),
        _node("fbm_cast", "fbm2", (-560, 0), {
            "folds": 0, "iterations": 4, "noise": 2, "offset": 0.5,
            "persistence": 0.48, "scale_x": 32, "scale_y": 32,
        }, seed=53),
        # Fine micro-scratches clamped cleanly via colorize (always 0..1, never negative!)
        _node("scratches_wear", "scratches", (-560, 240), {
            "angle": 25, "layers": 5, "length": 0.1, "randomness": 0.8, "waviness": 0.12, "width": 0.1,
        }, seed=59),
        _node("scratch_mask", "colorize", (-300, 240), {
            "gradient": _grad([
                (0.00, 0.0, 0.0, 0.0),
                (0.45, 0.0, 0.0, 0.0),
                (1.00, 0.28, 0.28, 0.28),
            ]),
        }),
        _node("col_paint", "colorize", (-280, -220), {
            "gradient": _grad([
                (0.00, 0.065, 0.075, 0.058),
                (0.50, 0.098, 0.110, 0.085),
                (1.00, 0.135, 0.148, 0.118),
            ]),
        }),
        _node("col_cast", "colorize", (-280, 0), {
            "gradient": _grey_grad(0.86, 1.05),
        }),
        _node("blend_paint", "blend2", (0, -140), {"amount1": 0.38, "blend_type1": 2}, seed=61),
        _node("col_bare", "colorize", (-60, 120), {
            "gradient": _grey_grad(0.26, 0.38),
        }),
        _node("blend_scratches", "blend2", (260, -80), {"amount1": 0.35, "blend_type1": 0}, seed=67),
        _node("metal_map", "colorize", (260, 140), {
            "gradient": _grad([
                (0.00, 0.22, 0.22, 0.22),
                (0.30, 0.78, 0.78, 0.78),
                (1.00, 0.85, 0.85, 0.85),
            ]),
        }),
        _node("rough_paint", "colorize", (0, -20), {
            "gradient": _grey_grad(0.42, 0.64),
        }),
        _node("col_rough_bare", "uniform_greyscale", (0, 320), {"color": 0.28}),
        _node("blend_rough", "blend2", (260, 280), {"amount1": 0.45, "blend_type1": 0}, seed=71),
        _node("blend_height", "blend2", (0, 440), {"amount1": 0.12, "blend_type1": 10}, seed=73),
        _node("normal_gun", "normal_map2", (480, 380), {
            "buffer": 1, "param2": 0, "size": 11, "strength": 0.20,
        }),
        _node("ao_gun", "occlusion2", (480, 520), {
            "param0": 11, "param1": 14, "param2": 0.85, "param3": 1,
        }),
    ]
    conns = [
        _conn("fbm_macro", 0, "col_paint", 0),
        _conn("fbm_cast", 0, "col_cast", 0),
        _conn("col_paint", 0, "blend_paint", 0),
        _conn("col_cast", 0, "blend_paint", 1),
        _conn("scratches_wear", 0, "scratch_mask", 0),
        _conn("fbm_cast", 0, "col_bare", 0),
        _conn("blend_paint", 0, "blend_scratches", 0),
        _conn("col_bare", 0, "blend_scratches", 1),
        _conn("scratch_mask", 0, "blend_scratches", 2),
        _conn("blend_scratches", 0, "Material", 0),
        _conn("scratch_mask", 0, "metal_map", 0),
        _conn("metal_map", 0, "Material", 1),
        _conn("fbm_macro", 0, "rough_paint", 0),
        _conn("rough_paint", 0, "blend_rough", 0),
        _conn("col_rough_bare", 0, "blend_rough", 1),
        _conn("scratch_mask", 0, "blend_rough", 2),
        _conn("blend_rough", 0, "Material", 2),
        _conn("fbm_cast", 0, "blend_height", 0),
        _conn("scratch_mask", 0, "blend_height", 1),
        _conn("blend_height", 0, "normal_gun", 0),
        _conn("normal_gun", 0, "Material", 4),
        _conn("blend_height", 0, "ao_gun", 0),
        _conn("ao_gun", 0, "Material", 5),
        _conn("blend_height", 0, "Material", 6),
    ]
    return _wrap_graph("tachanka_gunmetal", nodes, conns)


def build_tachanka_steel() -> Dict[str, Any]:
    """Forged dark iron / scuffed bare steel for wheel bands, axle, springs, brackets."""
    nodes = [
        _material_node(metallic=1.0, roughness=1.0, normal=1.0, ao=1.0, depth_scale=0.025),
        _node("fbm_forge", "fbm2", (-540, -180), {
            "folds": 0, "iterations": 5, "noise": 2, "offset": 0.4,
            "persistence": 0.55, "scale_x": 7, "scale_y": 7,
        }, seed=83),
        _node("fbm_brush", "fbm2", (-540, 40), {
            "folds": 0, "iterations": 4, "noise": 2, "offset": 0.1,
            "persistence": 0.48, "scale_x": 3, "scale_y": 24,
        }, seed=89),
        _node("scratches_steel", "scratches", (-540, 240), {
            "angle": 10, "layers": 6, "length": 0.1, "randomness": 0.75, "waviness": 0.12, "width": 0.1,
        }, seed=97),
        _node("blend_tex", "blend2", (-240, 40), {"amount1": 0.42, "blend_type1": 0}, seed=101),
        _node("blend_height", "blend2", (0, 140), {"amount1": 0.12, "blend_type1": 9}, seed=103),
        _node("col_steel", "colorize", (260, -120), {
            "gradient": _grad([
                (0.00, 0.16, 0.135, 0.115),
                (0.35, 0.25, 0.255, 0.265),
                (0.75, 0.37, 0.380, 0.395),
                (1.00, 0.48, 0.490, 0.505),
            ]),
        }),
        _node("metal_steel", "tones_map", (260, 40), {
            "in_max": 0.85, "in_min": 0.15, "out_max": 0.95, "out_min": 0.74,
        }),
        _node("rough_steel", "tones_map", (260, 200), {
            "in_max": 0.85, "in_min": 0.15, "out_max": 0.28, "out_min": 0.54,
        }),
        _node("normal_steel", "normal_map2", (480, 320), {
            "buffer": 1, "param2": 0, "size": 11, "strength": 0.22,
        }),
        _node("ao_steel", "occlusion2", (480, 460), {
            "param0": 11, "param1": 14, "param2": 0.85, "param3": 1,
        }),
    ]
    conns = [
        _conn("fbm_forge", 0, "blend_tex", 0),
        _conn("fbm_brush", 0, "blend_tex", 1),
        _conn("blend_tex", 0, "blend_height", 0),
        _conn("scratches_steel", 0, "blend_height", 1),
        _conn("blend_height", 0, "col_steel", 0),
        _conn("col_steel", 0, "Material", 0),
        _conn("blend_height", 0, "metal_steel", 0),
        _conn("metal_steel", 0, "Material", 1),
        _conn("blend_height", 0, "rough_steel", 0),
        _conn("rough_steel", 0, "Material", 2),
        _conn("blend_height", 0, "normal_steel", 0),
        _conn("normal_steel", 0, "Material", 4),
        _conn("blend_height", 0, "ao_steel", 0),
        _conn("ao_steel", 0, "Material", 5),
        _conn("blend_height", 0, "Material", 6),
    ]
    return _wrap_graph("tachanka_steel", nodes, conns)


def build_tachanka_brass() -> Dict[str, Any]:
    """Tarnished military brass for cartridge cases, water cap, and crank."""
    nodes = [
        _material_node(metallic=1.0, roughness=1.0, normal=1.0, ao=1.0, depth_scale=0.02),
        _node("fbm_tarnish", "fbm2", (-500, -100), {
            "folds": 0, "iterations": 4, "noise": 2, "offset": 0.3,
            "persistence": 0.5, "scale_x": 5, "scale_y": 5,
        }, seed=113),
        _node("scratches_brass", "scratches", (-500, 120), {
            "angle": 45, "layers": 4, "length": 0.1, "randomness": 0.7, "waviness": 0.1, "width": 0.1,
        }, seed=127),
        _node("blend_height", "blend2", (-180, 40), {"amount1": 0.10, "blend_type1": 9}, seed=131),
        _node("col_brass", "colorize", (180, -100), {
            "gradient": _grad([
                (0.00, 0.32, 0.23, 0.09),
                (0.45, 0.56, 0.42, 0.16),
                (0.85, 0.74, 0.58, 0.24),
                (1.00, 0.80, 0.64, 0.29),
            ]),
        }),
        _node("metal_brass", "uniform_greyscale", (420, 20), {"color": 0.92}),
        _node("rough_brass", "tones_map", (200, 140), {
            "in_max": 0.85, "in_min": 0.15, "out_max": 0.24, "out_min": 0.46,
        }),
        _node("normal_brass", "normal_map2", (420, 240), {
            "buffer": 1, "param2": 0, "size": 11, "strength": 0.18,
        }),
        _node("ao_brass", "occlusion2", (420, 380), {
            "param0": 11, "param1": 12, "param2": 0.8, "param3": 1,
        }),
    ]
    conns = [
        _conn("fbm_tarnish", 0, "blend_height", 0),
        _conn("scratches_brass", 0, "blend_height", 1),
        _conn("blend_height", 0, "col_brass", 0),
        _conn("col_brass", 0, "Material", 0),
        _conn("metal_brass", 0, "Material", 1),
        _conn("blend_height", 0, "rough_brass", 0),
        _conn("rough_brass", 0, "Material", 2),
        _conn("blend_height", 0, "normal_brass", 0),
        _conn("normal_brass", 0, "Material", 4),
        _conn("blend_height", 0, "ao_brass", 0),
        _conn("ao_brass", 0, "Material", 5),
        _conn("blend_height", 0, "Material", 6),
    ]
    return _wrap_graph("tachanka_brass", nodes, conns)


def main() -> None:
    root = Path(__file__).resolve().parents[2] / "assets" / "materials"
    builders = {
        "tachanka_wood": build_tachanka_wood,
        "tachanka_gunmetal": build_tachanka_gunmetal,
        "tachanka_steel": build_tachanka_steel,
        "tachanka_brass": build_tachanka_brass,
    }
    for slug, fn in builders.items():
        mat_dir = root / slug
        (mat_dir / "textures").mkdir(parents=True, exist_ok=True)
        out_path = mat_dir / f"{slug}.ptex"
        out_path.write_text(json.dumps(fn(), indent=2), encoding="utf-8")
        print(f"Wrote {out_path}")


if __name__ == "__main__":
    main()
