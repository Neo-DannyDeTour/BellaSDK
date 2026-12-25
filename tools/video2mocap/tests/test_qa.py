import numpy as np
import pytest
from synth import stand, walk

from video2mocap.qa.metrics import hf_energy_ratio, jitter, penetration, reprojection_error
from video2mocap.qa.review import Camera, render_contact_sheet, select_keyframes


def test_hf_energy_ratio_distinguishes_smooth_vs_noisy_and_validates_fps():
    smooth = walk(seconds=2.0, fps=30.0)
    hf_smooth = hf_energy_ratio(smooth, hf_cutoff_hz=10.0)
    assert 0.0 <= hf_smooth < 0.1

    # Add alternating frame-to-frame (Nyquist, 15 Hz) jitter to root position
    noisy = smooth.copy()
    alt = np.where(np.arange(noisy.num_frames) % 2 == 0, 0.25, -0.25)
    noisy.root_pos[:, 0] += alt
    hf_noisy = hf_energy_ratio(noisy, hf_cutoff_hz=10.0)
    assert hf_noisy > hf_smooth
    assert hf_noisy > 0.2

    # Static motion has zero AC energy -> returns 0.0
    static = stand(seconds=1.0, fps=30.0)
    assert hf_energy_ratio(static) == 0.0

    # Invalid fps must raise ValueError instead of ZeroDivisionError
    bad = stand(seconds=0.5, fps=30.0)
    bad.fps = 0.0
    with pytest.raises(ValueError, match="fps must be positive"):
        hf_energy_ratio(bad)
    bad.fps = -30.0
    with pytest.raises(ValueError, match="fps must be positive"):
        hf_energy_ratio(bad)


def test_jitter_short_clip_returns_zero():
    m = stand(seconds=0.1, fps=30.0)
    assert m.num_frames == 3
    assert jitter(m) == 0.0


def test_penetration_metric():
    m = stand(seconds=1.0, fps=30.0)
    # No contacts -> 0.0
    m.contacts = {}
    assert penetration(m) == 0.0

    # Raised standing pose has feet clearly above ground -> 0.0 penetration
    m.root_pos[:, 1] += 0.05
    m.contacts = {"LeftToeBase": np.ones(m.num_frames, dtype=bool)}
    assert penetration(m, ground=0.0, tol_m=0.01) == 0.0

    # Lower half the frames below ground - tol_m
    half = m.num_frames // 2
    m.root_pos[:half, 1] -= 0.15
    assert penetration(m, ground=0.0, tol_m=0.01) == pytest.approx(half / m.num_frames)


def test_reprojection_error_2d_and_3d_K_and_low_conf_nan():
    T, J = 5, 4
    pts_cam = np.zeros((T, J, 3))
    pts_cam[..., 0] = np.linspace(-0.5, 0.5, J)[None, :]
    pts_cam[..., 1] = np.linspace(0.2, 1.4, J)[None, :]
    pts_cam[..., 2] = 4.0

    K2d = np.array([[800.0, 0.0, 320.0], [0.0, 800.0, 240.0], [0.0, 0.0, 1.0]])
    proj = pts_cam @ K2d.T
    uv = proj[..., :2] / proj[..., 2:3]

    kp2d = np.concatenate([uv, np.ones((T, J, 1))], axis=-1)
    assert reprojection_error(pts_cam, K2d, kp2d) == pytest.approx(0.0, abs=1e-6)

    # Shift x by +3 px and y by +4 px -> Euclidean error = 5.0 px
    kp_shifted = kp2d.copy()
    kp_shifted[..., 0] += 3.0
    kp_shifted[..., 1] += 4.0
    K3d = np.tile(K2d, (T, 1, 1))
    assert reprojection_error(pts_cam, K3d, kp_shifted) == pytest.approx(5.0, abs=1e-6)

    # All confidences below threshold -> NaN
    kp_low = kp2d.copy()
    kp_low[..., 2] = 0.1
    assert np.isnan(reprojection_error(pts_cam, K2d, kp_low, conf_thr=0.5))


def test_camera_save_load_roundtrip(tmp_path):
    T = 6
    K = np.tile(np.array([[1000.0, 0.0, 640.0], [0.0, 1000.0, 360.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile(np.array([0.1, -0.2, 5.0]), (T, 1))
    cam = Camera(K=K, R=R, t=t)

    path = tmp_path / "cam.npz"
    cam.save(path)
    loaded = Camera.load(path)
    assert np.allclose(loaded.K, cam.K)
    assert np.allclose(loaded.R, cam.R)
    assert np.allclose(loaded.t, cam.t)


def test_select_keyframes_with_confidence_and_extra_scores():
    m = walk(seconds=3.0, fps=30.0)
    T = m.num_frames
    m.confidence = np.ones((T, m.skeleton.num_joints))
    m.confidence[45] = 0.05
    extra = np.zeros(T)
    extra[25] = 10.0

    ks = select_keyframes(m, max_frames=12, extra_scores=extra)
    assert ks[0] == 0 and ks[-1] == T - 1
    assert 25 in ks or 45 in ks


def test_render_contact_sheet_skeleton_only_and_video_overlay_and_empty_error(tmp_path):
    m = walk(seconds=1.0, fps=30.0)
    m.contacts = {"LeftToeBase": np.arange(m.num_frames) % 2 == 0}
    frames = [0, 5, 10, 15]

    # Skeleton-only mode
    skel_out = render_contact_sheet(m, frames, tmp_path / "skel.png", cols=2, title="Skeleton Only")
    assert skel_out.exists()
    assert skel_out.stat().st_size > 1000

    # Video-overlay mode with camera and 2D keypoints
    T = m.num_frames
    K = np.tile(np.array([[400.0, 0.0, 64.0], [0.0, 400.0, 48.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile(np.array([0.0, -0.8, 4.0]), (T, 1))
    cam = Camera(K=K, R=R, t=t)
    gpos, _ = m.fk()
    uv, _ = cam.project(gpos)
    kp2d = np.concatenate([uv, np.ones((T, m.skeleton.num_joints, 1))], axis=-1)
    vframes = {f: np.full((96, 128, 3), 180, dtype=np.uint8) for f in frames}

    vid_out = render_contact_sheet(
        m, frames, tmp_path / "overlay.png", video_frames=vframes, camera=cam, kp2d=kp2d, cols=2, title="Overlay"
    )
    assert vid_out.exists()
    assert vid_out.stat().st_size > 1000

    # Empty frames must raise ValueError instead of crashing matplotlib
    with pytest.raises(ValueError, match="frames must be non-empty"):
        render_contact_sheet(m, [], tmp_path / "empty.png")

    # Non-positive cols must raise ValueError
    with pytest.raises(ValueError, match="cols must be positive"):
        render_contact_sheet(m, frames, tmp_path / "bad_cols.png", cols=0)
