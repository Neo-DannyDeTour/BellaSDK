import numpy as np
import pytest
from synth import add_noise, stand, walk

from video2mocap import quat
from video2mocap.io.bvh import read_bvh, write_bvh
from video2mocap.motion import Motion
from video2mocap.pipeline import postprocess
from video2mocap.process.edit import apply_edits
from video2mocap.process.filters import smooth_motion
from video2mocap.process.ik import two_bone_ik
from video2mocap.qa.metrics import foot_skate, jitter
from video2mocap.qa.review import select_keyframes
from video2mocap.rigs import TEST_HUMANOID_PROFILE

RNG = np.random.default_rng(42)


@pytest.mark.parametrize("order", ["XYZ", "XZY", "YXZ", "YZX", "ZXY", "ZYX"])
def test_euler_roundtrip(order):
    q = quat.normalize(RNG.standard_normal((500, 4)))
    e = quat.to_euler(q, order)
    q2 = quat.from_euler(e, order)
    assert np.allclose(np.abs(np.sum(q * q2, -1)), 1.0, atol=1e-6)


def test_matrix_and_rotvec_roundtrip():
    q = quat.normalize(RNG.standard_normal((500, 4)))
    assert np.allclose(np.abs(np.sum(q * quat.from_matrix(quat.to_matrix(q)), -1)), 1.0, atol=1e-8)
    assert np.allclose(np.abs(np.sum(q * quat.from_rotvec(quat.to_rotvec(q)), -1)), 1.0, atol=1e-8)


def test_bvh_roundtrip(tmp_path):
    m = add_noise(walk(), rot_deg=20)
    write_bvh(m, tmp_path / "a.bvh")
    m2 = read_bvh(tmp_path / "a.bvh")
    p1, _ = m.fk()
    p2, _ = m2.fk()
    assert sorted(m2.skeleton.names) == sorted(m.skeleton.names)
    idx = [m2.skeleton.index(n) for n in m.skeleton.names]  # BVH stores joints depth-first
    assert np.abs(p1 - p2[:, idx]).max() < 1e-5
    assert m2.fps == pytest.approx(m.fps)


def test_save_load(tmp_path):
    m = walk()
    m.contacts = {"LeftToeBase": np.arange(m.num_frames) % 2 == 0}
    m.meta = {"source": "unit"}
    m.save(tmp_path / "m.npz")
    m2 = Motion.load(tmp_path / "m.npz")
    assert np.allclose(m2.local_rot, m.local_rot) and np.allclose(m2.root_pos, m.root_pos)
    assert (m2.contacts["LeftToeBase"] == m.contacts["LeftToeBase"]).all()
    assert m2.meta == m.meta


def test_two_bone_ik_reaches_target_and_keeps_foot():
    m = walk()
    sk = m.skeleton
    a, b, c = sk.index("LeftUpLeg"), sk.index("LeftLeg"), sk.index("LeftFoot")
    gpos, grot = m.fk()
    target = gpos[:, c] + np.array([0.05, 0.08, -0.04])
    two_bone_ik(m, (a, b, c), target, np.ones(m.num_frames))
    gpos2, grot2 = m.fk()
    assert np.linalg.norm(gpos2[:, c] - target, axis=-1).max() < 1e-3
    assert np.allclose(np.abs(np.sum(grot2[:, c] * grot[:, c], -1)), 1.0, atol=1e-6)
    # bone lengths unchanged by construction
    assert np.allclose(np.linalg.norm(gpos2[:, b] - gpos2[:, a], axis=-1), 0.42, atol=1e-9)


def test_smoothing_removes_noise_but_keeps_motion():
    clean = walk()
    noisy = add_noise(clean, rot_deg=3, pos_m=0.01)
    sm = smooth_motion(noisy)
    pc, _ = clean.fk()
    pn, _ = noisy.fk()
    ps, _ = sm.fk()
    assert jitter(sm) < 0.2 * jitter(noisy)
    # white noise inside the motion band cannot be removed without removing motion; demand improvement
    assert np.abs(ps - pc).mean() < 0.8 * np.abs(pn - pc).mean()


def test_smoothing_preserves_clean_motion():
    """Faithfulness: a clean motion must come out of the filter essentially unchanged."""
    clean = walk()
    pc, _ = clean.fk()
    ps, _ = smooth_motion(clean).fk()
    assert np.abs(ps - pc).max() < 0.015  # < 1.5 cm anywhere, even at the synthetic heel strikes
    assert np.abs(ps - pc).mean() < 0.002


def test_postprocess_kills_foot_skate_when_standing():
    raw = add_noise(stand(), rot_deg=1.0, pos_m=0.01, seed=3)
    # slow drift, the classic video-mocap skate
    raw.root_pos[:, 0] += np.linspace(0, 0.15, raw.num_frames)
    out, metrics = postprocess(raw, TEST_HUMANOID_PROFILE)
    assert all(v.mean() > 0.9 for v in out.contacts.values())
    assert metrics["final"]["foot_skate_cm_s_mean"] < 0.5
    assert metrics["final"]["foot_skate_cm_s_mean"] < 0.1 * metrics["raw"]["foot_skate_cm_s_mean"]


def test_postprocess_walk_has_alternating_contacts_and_low_skate():
    clean = walk(seconds=5)
    gt = clean.copy()
    gt.contacts = {}
    raw = add_noise(clean, rot_deg=1.0, pos_m=0.005, seed=7)
    out, metrics = postprocess(raw, TEST_HUMANOID_PROFILE)
    left, right = out.contacts["LeftToeBase"], out.contacts["RightToeBase"]
    assert 0.2 < left.mean() < 0.8 and 0.2 < right.mean() < 0.8
    assert metrics["final"]["foot_skate_cm_s_mean"] < metrics["before_foot_lock"]["foot_skate_cm_s_mean"]
    assert metrics["final"]["foot_skate_cm_s_mean"] < 2.0
    # the walk still travels: foot lock must not freeze the character
    assert out.root_pos[-1, 2] - out.root_pos[0, 2] > 4.5
    # faithfulness: post-processed motion stays close to ground truth
    pg, _ = clean.fk()
    po, _ = out.fk()
    assert np.abs(po - pg).mean() < 0.02


def test_edits_with_falloff():
    m = walk()
    j = m.skeleton.index("LeftForeArm")
    out = apply_edits(m, [{"op": "rotate", "joint": "LeftForeArm", "frames": [40, 50], "euler_deg": [0, 0, 30],
                           "falloff": 5}])
    d = np.abs(np.sum(out.local_rot[:, j] * m.local_rot[:, j], -1))
    assert np.allclose(d[:34], 1.0) and np.allclose(d[56:], 1.0)
    ang = np.degrees(2 * np.arccos(np.clip(d, -1, 1)))
    assert np.allclose(ang[40:51], 30.0, atol=1e-4)
    assert 0 < ang[37] < 30
    out2 = apply_edits(out, [{"op": "trim", "frames": [10, 59]}])
    assert out2.num_frames == 50


def test_keyframes():
    m = walk(seconds=10)
    ks = select_keyframes(m, max_frames=20)
    assert ks[0] == 0 and ks[-1] == m.num_frames - 1
    assert ks == sorted(ks)
    assert max(np.diff(ks)) <= 2 * m.num_frames // 20


def test_foot_skate_metric_zero_for_static():
    m = stand()
    m.contacts = {"LeftToeBase": np.ones(m.num_frames, bool)}
    assert foot_skate(m)["LeftToeBase"] == pytest.approx(0.0, abs=1e-9)


def test_quat_normalize_zero_norm_returns_identity():
    q_zero = np.zeros(4)
    out = quat.normalize(q_zero)
    assert np.all(np.isfinite(out))
    assert np.allclose(out, [1.0, 0.0, 0.0, 0.0])

    batch = np.array([[0.0, 0.0, 0.0, 0.0], [0.0, 3.0, 4.0, 0.0], [1e-15, 0.0, 0.0, 0.0]])
    out_b = quat.normalize(batch)
    assert np.all(np.isfinite(out_b))
    assert np.allclose(out_b[0], [1.0, 0.0, 0.0, 0.0])
    assert np.allclose(out_b[1], [0.0, 0.6, 0.8, 0.0])
    assert np.allclose(out_b[2], [1.0, 0.0, 0.0, 0.0])


def test_quat_between_zero_norm_returns_identity():
    ident = np.array([1.0, 0.0, 0.0, 0.0])
    q1 = quat.between(np.zeros(3), np.array([1.0, 0.0, 0.0]))
    q2 = quat.between(np.array([0.0, 1.0, 0.0]), np.zeros(3))
    q3 = quat.between(np.zeros(3), np.zeros(3))
    for q in (q1, q2, q3):
        assert np.all(np.isfinite(q))
        assert np.allclose(q, ident)

    u = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0]])
    v = np.array([[0.0, 1.0, 0.0], [0.0, 1.0, 0.0], [-1.0, 0.0, 0.0]])
    qb = quat.between(u, v)
    assert np.all(np.isfinite(qb))
    assert np.allclose(qb[0], ident)
    assert np.allclose(quat.rotate(qb[1], u[1]), v[1], atol=1e-6)
    assert np.allclose(quat.rotate(qb[2], u[2]), v[2], atol=1e-6)


def test_apply_edits_all_operations():
    m = walk(seconds=1.0)
    m.confidence = np.ones((m.num_frames, m.skeleton.num_joints))
    j = m.skeleton.index("LeftForeArm")

    # rotate in local space using explicit quaternion
    dq = quat.from_axis_angle(np.array([0.0, 0.0, 1.0]), np.radians(20.0))
    out_q = apply_edits(m, [{"op": "rotate", "joint": "LeftForeArm", "frames": [5, 10], "quat": dq.tolist()}])
    expected_local = quat.normalize(quat.mul(m.local_rot[5:11, j], np.broadcast_to(dq, (6, 4))))
    assert np.allclose(np.abs(np.sum(out_q.local_rot[5:11, j] * expected_local, -1)), 1.0, atol=1e-6)

    # rotate in parent space (left-multiplication differs from local right-multiplication on non-commuting axes)
    m_rot = m.copy()
    m_rot.local_rot[:, j] = quat.from_axis_angle(np.array([1.0, 0.0, 0.0]), np.radians(45.0))
    out_parent = apply_edits(
        m_rot,
        [{"op": "rotate", "joint": "LeftForeArm", "frames": [2, 6], "euler_deg": [0, 30, 0], "space": "parent"}],
    )
    dq_y = quat.from_euler(np.array([0.0, 30.0, 0.0]), "XYZ")
    expected_parent = quat.normalize(quat.mul(np.broadcast_to(dq_y, (5, 4)), m_rot.local_rot[2:7, j]))
    assert np.allclose(np.abs(np.sum(out_parent.local_rot[2:7, j] * expected_parent, -1)), 1.0, atol=1e-6)

    # set_rotation
    out_set = apply_edits(
        m,
        [{"op": "set_rotation", "joint": "LeftForeArm", "frames": [8, 12], "euler_deg": [10, 20, 30], "falloff": 2}],
    )
    target_q = quat.from_euler(np.array([10.0, 20.0, 30.0]), "XYZ")
    assert np.allclose(np.abs(np.sum(out_set.local_rot[8:13, j] * target_q, -1)), 1.0, atol=1e-6)

    # offset_root
    out_off = apply_edits(m, [{"op": "offset_root", "frames": [0, 5], "delta_m": [0.1, -0.05, 0.2], "falloff": 2}])
    assert np.allclose(out_off.root_pos[0:6] - m.root_pos[0:6], [0.1, -0.05, 0.2])
    assert np.allclose(out_off.root_pos[10:], m.root_pos[10:])

    # set_contact (single integer frame and range)
    out_c = apply_edits(
        m,
        [
            {"op": "set_contact", "joint": "LeftToeBase", "frames": 4, "value": True},
            {"op": "set_contact", "joint": "LeftToeBase", "frames": [10, 15], "value": True},
            {"op": "set_contact", "joint": "LeftToeBase", "frames": [12, 13], "value": False},
        ],
    )
    assert out_c.contacts["LeftToeBase"][4]
    assert out_c.contacts["LeftToeBase"][10:12].all()
    assert not out_c.contacts["LeftToeBase"][12:14].any()
    assert out_c.contacts["LeftToeBase"][14:16].all()

    # trim preserves confidence and contacts slices
    out_trim = apply_edits(out_c, [{"op": "trim", "frames": [5, 19]}])
    assert out_trim.num_frames == 15
    assert out_trim.confidence.shape[0] == 15
    assert out_trim.contacts["LeftToeBase"].shape[0] == 15

    # unknown op raises ValueError
    with pytest.raises(ValueError, match="unknown edit op"):
        apply_edits(m, [{"op": "explode"}])


def test_two_bone_ik_edge_cases_no_nans():
    m = stand(seconds=0.3)
    sk = m.skeleton
    a, b, c = sk.index("LeftUpLeg"), sk.index("LeftLeg"), sk.index("LeftFoot")

    # Zero weight returns early without changing rotations
    before = m.local_rot.copy()
    two_bone_ik(m, (a, b, c), np.zeros((m.num_frames, 3)), np.zeros(m.num_frames))
    assert np.allclose(m.local_rot, before)

    # Straight chain with pole vector bends cleanly without NaNs
    gpos, _ = m.fk()
    target = gpos[:, c] + np.array([0.0, 0.15, 0.05])
    pole = np.tile([0.0, 0.0, 1.0], (m.num_frames, 1))
    two_bone_ik(m, (a, b, c), target, np.ones(m.num_frames), pole=pole)
    assert np.all(np.isfinite(m.local_rot))

    # Degenerate zero-length bones must not emit NaN quaternions
    m_zero = stand(seconds=0.2)
    m_zero.skeleton.offsets[b] = [0.0, 0.0, 0.0]
    m_zero.skeleton.offsets[c] = [0.0, 0.0, 0.0]
    two_bone_ik(m_zero, (a, b, c), np.ones((m_zero.num_frames, 3)), np.ones(m_zero.num_frames))
    assert np.all(np.isfinite(m_zero.local_rot))
    assert np.allclose(np.linalg.norm(m_zero.local_rot, axis=-1), 1.0, atol=1e-6)


def test_bvh_rejects_non_positive_fps_and_frame_time(tmp_path):
    m_bad = stand(seconds=0.2, fps=0.0)
    with pytest.raises(ValueError, match="fps must be positive"):
        write_bvh(m_bad, tmp_path / "bad.bvh")

    m_ok = stand(seconds=0.2, fps=30.0)
    bvh_p = tmp_path / "ok.bvh"
    write_bvh(m_ok, bvh_p)
    zero_ft = bvh_p.read_text(encoding="utf-8").replace("Frame Time: 0.03333333", "Frame Time: 0.0")
    bad_bvh = tmp_path / "zero_ft.bvh"
    bad_bvh.write_text(zero_ft, encoding="utf-8")
    with pytest.raises(ValueError, match="Frame Time must be positive"):
        read_bvh(bad_bvh)
