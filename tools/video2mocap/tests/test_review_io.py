import sys
import types

import numpy as np
from synth import walk

from video2mocap import quat, review_io


def _write_fake_track(track_dir):
    m = walk(seconds=0.5)
    sk = m.skeleton
    T = m.num_frames
    K = np.tile(np.array([[1000.0, 0.0, 640.0], [0.0, 1000.0, 360.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile([0.0, 0.0, 5.0], (T, 1))
    np.savez(
        track_dir / "motion_raw.npz",
        joint_names=np.array(sk.names),
        parents=sk.parents,
        offsets=sk.offsets,
        rest_rot=quat.identity((sk.num_joints,)),
        bvh_local=m.local_rot,
        root_pos=m.root_pos,
        fps=30.0,
        frame_start=0,
        frame_end=T - 1,
        track_id=1,
        kp2d=np.zeros((T, sk.num_joints, 3)),
        K=K,
        cam_R=R,
        cam_t=t,
    )


def test_read_frames_selects_requested_and_stops_early(monkeypatch, tmp_path):
    yielded = []

    def fake_imiter(path, plugin=None):
        assert plugin == "pyav"
        for i in range(20):
            yielded.append(i)
            yield np.full((4, 4, 3), i, dtype=np.uint8)

    imageio_mod = types.ModuleType("imageio")
    v3_mod = types.ModuleType("imageio.v3")
    v3_mod.imiter = fake_imiter
    imageio_mod.v3 = v3_mod
    monkeypatch.setitem(sys.modules, "imageio", imageio_mod)
    monkeypatch.setitem(sys.modules, "imageio.v3", v3_mod)

    frames = review_io.read_frames(tmp_path / "clip.mp4", [1, 4])
    assert set(frames.keys()) == {1, 4}
    assert int(frames[1][0, 0, 0]) == 1
    assert int(frames[4][0, 0, 0]) == 4
    # Stopped immediately after collecting frame 4
    assert yielded == [0, 1, 2, 3, 4]


def test_load_review_inputs_with_and_without_clip(monkeypatch, tmp_path):
    _write_fake_track(tmp_path)

    video, cam, kp2d = review_io.load_review_inputs(tmp_path, [0, 2])
    assert video is None
    assert cam.K.shape[1:] == (3, 3)
    assert kp2d.ndim == 3

    (tmp_path / "clip.mp4").write_bytes(b"fake")
    sentinel = {0: np.zeros((2, 2, 3), dtype=np.uint8)}
    monkeypatch.setattr(review_io, "read_frames", lambda clip, fs: sentinel if fs == [0, 2] else {})
    video2, _cam2, _kp2d2 = review_io.load_review_inputs(tmp_path, [0, 2])
    assert video2 is sentinel
