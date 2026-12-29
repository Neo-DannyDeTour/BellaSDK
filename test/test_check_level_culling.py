"""Unit tests for tools/scripts/check_level_culling.py."""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_level_culling as checker  # noqa: E402


class CheckLevelCullingTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self._tmpdir.name)

    def tearDown(self) -> None:
        self._tmpdir.cleanup()

    def _write_scene(self, rel_path: str, content: str) -> Path:
        target = self.root / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
        return target

    def test_repository_playable_levels_pass_check(self) -> None:
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            exit_code = checker.main([])
        self.assertEqual(exit_code, 0, msg=stderr.getvalue())
        self.assertIn("Checked 3 level scene(s)", stdout.getvalue())

    def test_unfaded_decal_fails(self) -> None:
        scene = self._write_scene(
            "bad_decal.tscn",
            """\
[gd_scene format=3]

[node name="Level" type="Node3D"]

[node name="WallGrime" type="Decal" parent="."]
size = Vector3(2, 1, 2)
""",
        )
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            exit_code = checker.main([str(scene)])
        self.assertEqual(exit_code, 1)
        self.assertIn("WallGrime", stderr.getvalue())
        self.assertIn("decal_fade", stderr.getvalue())

    def test_unfaded_local_lights_fail_while_directional_passes(self) -> None:
        scene = self._write_scene(
            "bad_lights.tscn",
            """\
[gd_scene format=3]

[node name="Level" type="Node3D"]

[node name="Sun" type="DirectionalLight3D" parent="."]

[node name="RoomLamp" type="OmniLight3D" parent="."]
omni_range = 8.0

[node name="HallSpot" type="SpotLight3D" parent="."]
spot_range = 20.0
""",
        )
        violations = checker.check_file(scene)
        self.assertEqual(len(violations), 2)
        kinds = {v.kind for v in violations}
        names = {v.node_path for v in violations}
        self.assertEqual(kinds, {"light_fade"})
        self.assertEqual(names, {"RoomLamp", "HallSpot"})

    def test_opted_out_light_and_decal_pass(self) -> None:
        scene = self._write_scene(
            "opted_out.tscn",
            """\
[gd_scene format=3]

[node name="Level" type="Node3D"]

[node name="IgnoredLight" type="OmniLight3D" parent="." groups=["ignore_global_video_settings"]]
omni_range = 8.0

[node name="IgnoredDecal" type="Decal" parent="." groups=["no_auto_cull"]]
size = Vector3(2, 1, 2)

[node name="MetaIgnoredDecal" type="Decal" parent="."]
metadata/no_auto_cull = true
""",
        )
        self.assertEqual(checker.check_file(scene), [])

    def test_unculled_small_primitive_mesh_fails_and_culled_passes(self) -> None:
        bad_scene = self._write_scene(
            "bad_prop.tscn",
            """\
[gd_scene format=3]

[sub_resource type="BoxMesh" id="BoxMesh_crate"]
size = Vector3(1, 1, 1)

[node name="Level" type="Node3D"]

[node name="CrateSmall" type="MeshInstance3D" parent="."]
mesh = SubResource("BoxMesh_crate")
""",
        )
        violations = checker.check_file(bad_scene)
        self.assertEqual(len(violations), 1)
        self.assertEqual(violations[0].kind, "mesh_culling")
        self.assertEqual(violations[0].node_path, "CrateSmall")

        good_scene = self._write_scene(
            "good_prop.tscn",
            """\
[gd_scene format=3]

[sub_resource type="BoxMesh" id="BoxMesh_crate"]
size = Vector3(1, 1, 1)

[sub_resource type="PlaneMesh" id="PlaneMesh_landmark"]
size = Vector2(20, 20)

[node name="Level" type="Node3D"]

[node name="CrateSmall" type="MeshInstance3D" parent="."]
visibility_range_end = 30.0
visibility_range_end_margin = 5.0
visibility_range_fade_mode = 1
cast_shadow = 0
mesh = SubResource("BoxMesh_crate")

[node name="HugeLandmark" type="MeshInstance3D" parent="."]
mesh = SubResource("PlaneMesh_landmark")

[node name="RoomLamp" type="OmniLight3D" parent="."]
distance_fade_enabled = true
distance_fade_begin = 25.0

[node name="WallGrime" type="Decal" parent="."]
distance_fade_enabled = true
distance_fade_begin = 30.0
""",
        )
        self.assertEqual(checker.check_file(good_scene), [])


if __name__ == "__main__":
    unittest.main()
