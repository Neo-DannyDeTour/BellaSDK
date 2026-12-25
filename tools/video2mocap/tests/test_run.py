import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest
from synth import walk

from video2mocap import quat, run
from video2mocap.motion import Motion, Skeleton
from video2mocap.qa.review import Camera
from video2mocap.rigs import TEST_HUMANOID_OFFSETS, TEST_HUMANOID_PARENTS


def _soma_like_motion(seconds: float = 0.6, fps: float = 30.0) -> Motion:
    """Create a synthetic motion with SOMA-77 leg joint naming (LeftLeg/LeftShin)."""
    m = walk(seconds=seconds, fps=fps)
    rename = {
        "LeftUpLeg": "LeftLeg",
        "LeftLeg": "LeftShin",
        "RightUpLeg": "RightLeg",
        "RightLeg": "RightShin",
    }
    names = [rename.get(n, n) for n in m.skeleton.names]
    sk = Skeleton(names, np.array(TEST_HUMANOID_PARENTS), np.array(TEST_HUMANOID_OFFSETS, float))
    return Motion(sk, m.fps, m.root_pos.copy(), m.local_rot.copy())


def _write_synthetic_track(tdir: Path, m: Motion, track_id: int = 0, shift_x: float = 0.0) -> None:
    tdir.mkdir(parents=True, exist_ok=True)
    T = m.num_frames
    sk = m.skeleton
    K = np.tile(np.array([[800.0, 0.0, 320.0], [0.0, 800.0, 240.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile(np.array([shift_x, -0.8, 5.0]), (T, 1))
    cam = Camera(K, R, t)
    gpos, _ = m.fk()
    uv, _ = cam.project(gpos)
    kp2d = np.concatenate([uv, np.ones((T, sk.num_joints, 1))], axis=-1)

    np.savez(
        tdir / "motion_raw.npz",
        joint_names=np.array(sk.names),
        parents=sk.parents,
        offsets=sk.offsets,
        rest_rot=quat.identity((sk.num_joints,)),
        bvh_local=m.local_rot,
        root_pos=m.root_pos,
        fps=m.fps,
        frame_start=0,
        frame_end=T - 1,
        track_id=track_id,
        kp2d=kp2d,
        K=K,
        cam_R=R,
        cam_t=t,
    )


def test_to_wsl_path_windows_style(monkeypatch):
    class FakeWinPath:
        drive = "D:"

        def __init__(self, _p):
            pass

        def resolve(self):
            return self

        def as_posix(self):
            return "D:/Projects/video/clip.mp4"

    monkeypatch.setattr(run, "Path", FakeWinPath)
    assert run.to_wsl_path(Path("D:/Projects/video/clip.mp4")) == "/mnt/d/Projects/video/clip.mp4"


def test_run_backend_gemx_linux_and_windows_commands(monkeypatch, tmp_path):
    cmds = []
    monkeypatch.setattr(subprocess, "run", lambda cmd, check=True: cmds.append((cmd, check)))

    video = tmp_path / "in.mp4"
    out = tmp_path / "out"

    # Linux branch with static_cam=True
    monkeypatch.setattr(sys, "platform", "linux")
    run.run_backend_gemx(video, out, static_cam=True, max_people=4, extra=["--no_imgfeat"])
    cmd, check = cmds[0]
    assert check is True
    assert cmd[0] == "bash"
    assert cmd[1].endswith("backends/gemx/run_wsl.sh")
    assert cmd[2:4] == [str(video), str(out)]
    assert "--max_people" in cmd and "4" in cmd
    assert "--no_imgfeat" in cmd and "--static_cam" in cmd

    # Windows branch with static_cam=False
    monkeypatch.setattr(sys, "platform", "win32")
    monkeypatch.setattr(run, "to_wsl_path", lambda p: f"/mnt/c/{Path(p).name}")
    run.run_backend_gemx(video, out, static_cam=False, max_people=2, extra=[])
    cmd_win, check_win = cmds[1]
    assert check_win is True
    assert cmd_win[:5] == ["wsl", "-d", "Ubuntu", "--exec", "bash"]
    assert "--static_cam" not in cmd_win
    assert "--max_people" in cmd_win and "2" in cmd_win


def test_camera_for_applies_place_on_ground_shifts():
    m = walk(seconds=0.2)
    T = m.num_frames
    K = np.tile(np.eye(3), (T, 1, 1))
    R = np.tile(quat.to_matrix(quat.from_axis_angle(np.array([0.0, 1.0, 0.0]), np.pi / 2)), (T, 1, 1))
    t = np.tile(np.array([1.0, 2.0, 3.0]), (T, 1))
    cam = Camera(K, R, t)

    m.meta["history"] = [
        {"op": "smooth"},
        {"op": "place_on_ground", "shift": [0.0, -0.1, 0.2]},
        {"op": "place_on_ground", "shift": [0.5, 0.0, 0.0]},
    ]
    cam2 = run.camera_for(m, cam)
    expected_shift = np.array([0.5, -0.1, 0.2])
    expected_t = t - np.einsum("tij,j->ti", R, expected_shift)
    assert np.allclose(cam2.t, expected_t)
    assert np.allclose(cam2.K, cam.K) and np.allclose(cam2.R, cam.R)


def test_reprojection_px_accuracy_and_edge_cases():
    m = walk(seconds=0.3)
    T, J = m.num_frames, m.skeleton.num_joints
    K = np.tile(np.array([[800.0, 0.0, 320.0], [0.0, 800.0, 240.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile(np.array([0.0, -0.8, 5.0]), (T, 1))
    cam = Camera(K, R, t)

    gpos, _ = m.fk()
    uv, _ = cam.project(gpos)
    kp2d = np.concatenate([uv, np.ones((T, J, 1))], axis=-1)
    assert run.reprojection_px(m, cam, kp2d) == pytest.approx(0.0, abs=1e-6)

    # Shift keypoints by (6, 8) -> 10 px error
    kp_shifted = kp2d.copy()
    kp_shifted[..., 0] += 6.0
    kp_shifted[..., 1] += 8.0
    assert run.reprojection_px(m, cam, kp_shifted) == pytest.approx(10.0, abs=1e-6)

    # Mismatched joint count -> NaN
    assert np.isnan(run.reprojection_px(m, cam, np.zeros((T, J - 1, 3))))

    # Low confidence -> NaN
    kp_low = kp2d.copy()
    kp_low[..., 2] = 0.1
    assert np.isnan(run.reprojection_px(m, cam, kp_low, conf_thr=0.5))


def test_run_video_rejects_unknown_backend(tmp_path):
    with pytest.raises(ValueError, match="unknown backend"):
        run.run_video(str(tmp_path / "v.mp4"), str(tmp_path / "out"), backend="bogus")


def test_run_video_end_to_end_with_stubbed_backend_and_exports(monkeypatch, tmp_path):
    video = tmp_path / "demo.mp4"
    video.write_bytes(b"fake")
    out_dir = tmp_path / "out"

    m0 = _soma_like_motion(seconds=0.6)
    m1 = _soma_like_motion(seconds=0.6)
    backend_calls = []

    def fake_backend(vid_p, out_p, static_cam, max_people, extra):
        backend_calls.append((vid_p, out_p, static_cam, max_people, extra))
        _write_synthetic_track(out_p / "track_00", m0, track_id=0, shift_x=0.0)
        _write_synthetic_track(out_p / "track_01", m1, track_id=1, shift_x=0.4)
        run_meta = {
            "video": str(vid_p),
            "fps": m0.fps,
            "frames": m0.num_frames,
            "width": 640,
            "height": 480,
            "tracks": [
                {"dir": "track_00", "start": 0, "end": m0.num_frames - 1},
                {"dir": "track_01", "start": 0, "end": m1.num_frames - 1},
            ],
        }
        (out_p / "run.json").write_text(json.dumps(run_meta), encoding="utf-8")

    export_calls = []
    import video2mocap.blender as blender_mod

    monkeypatch.setattr(run, "run_backend_gemx", fake_backend)
    monkeypatch.setattr(blender_mod, "bvh_to_fbx", lambda s, d, fps=None: export_calls.append(("fbx", s, d, fps)))
    monkeypatch.setattr(blender_mod, "bvh_to_glb", lambda s, d, fps=None: export_calls.append(("glb", s, d, fps)))

    summary = run.run_video(
        str(video), str(out_dir), static_cam=True, max_people=4, extra=["--fast"], fbx=True, glb=True
    )

    assert len(backend_calls) == 1
    assert len(summary["tracks"]) == 2
    assert (out_dir / "summary.json").exists()
    for tname in ("track_00", "track_01"):
        tdir = out_dir / tname
        assert (tdir / "clean.npz").exists()
        assert (tdir / "clean.bvh").exists()
        assert (tdir / "metrics.json").exists()
        assert (tdir / "review.png").exists()
        metrics = json.loads((tdir / "metrics.json").read_text(encoding="utf-8"))
        assert np.isfinite(metrics["raw"]["reproj_px"])
        assert np.isfinite(metrics["final"]["reproj_px"])

    assert len(export_calls) == 4
    assert all(call[3] == pytest.approx(m0.fps) for call in export_calls)

    # Re-running when run.json already exists skips run_backend_gemx
    run.run_video(str(video), str(out_dir), static_cam=False, fbx=False, glb=False)
    assert len(backend_calls) == 1
