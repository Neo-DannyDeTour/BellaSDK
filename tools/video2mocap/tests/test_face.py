import numpy as np
import pytest

from video2mocap import quat
from video2mocap.face.attach import resample_take
from video2mocap.face.capture import FaceTake, _apply_frame_rotation, _fill_gaps, _iter_frames
from video2mocap.face.sync import ENV_HZ, detect_clap, offset_by_audio


def _env_with_clap(seconds, clap_s, seed):
    rng = np.random.default_rng(seed)
    e = 0.01 + 0.002 * rng.random(int(seconds * ENV_HZ))
    k = int(clap_s * ENV_HZ)
    e[k : k + 6] = [0.9, 0.6, 0.3, 0.15, 0.08, 0.04]
    return e


def test_clap_detection_and_offset():
    a, b = _env_with_clap(8, 1.25, 0), _env_with_clap(8, 2.40, 1)
    assert abs(detect_clap(a) - 1.25) < 0.011 and abs(detect_clap(b) - 2.40) < 0.011


def test_audio_cross_correlation_offset():
    rng = np.random.default_rng(3)
    speech = np.abs(np.convolve(rng.standard_normal(20 * ENV_HZ), np.ones(20) / 20, "same")) + 0.01
    a = speech[200 : 200 + 10 * ENV_HZ]
    b = speech[200 + int(1.3 * ENV_HZ) : 200 + int(1.3 * ENV_HZ) + 10 * ENV_HZ]  # B starts 1.3 s later
    off, conf = offset_by_audio(a, b)
    assert abs(off - (-1.3)) < 0.01 and conf > 0.5  # t_B = t_A - 1.3


def test_gap_fill_and_resample():
    T, K = 30, 52
    C = np.tile(np.linspace(0, 1, T)[:, None], (1, K))
    R = quat.identity((T,))
    valid = np.ones(T, bool)
    valid[10:13] = False
    C[10:13] = np.nan
    R[10:13] = np.nan
    C2, R2 = _fill_gaps(C, R, valid, max_gap=5)
    assert np.allclose(C2[10:13, 0], np.linspace(0, 1, T)[10:13])
    take = FaceTake(30.0, [f"b{k}" for k in range(K)], C2, R2, valid)
    curves, _rot, ok = resample_take(take, np.array([0.5, 0.5 + 1 / 60, 5.0]))
    assert np.isclose(curves[0, 0], C2[15, 0]) and np.isclose(curves[1, 0], (C2[15, 0] + C2[16, 0]) / 2)
    assert ok[0] and not ok[2] and curves[2].sum() == 0


def test_apply_frame_rotation_all_orientations():
    # 2x3 image with unique marker values per corner
    img = np.zeros((2, 3, 3), dtype=np.uint8)
    img[0, 0] = [10, 0, 0]  # top-left
    img[0, 2] = [20, 0, 0]  # top-right
    img[1, 0] = [30, 0, 0]  # bottom-left
    img[1, 2] = [40, 0, 0]  # bottom-right

    out_0 = _apply_frame_rotation(img, 0)
    assert out_0 is img

    # 90 CCW: top-right moves to top-left; shape (2,3) -> (3,2)
    out_90 = _apply_frame_rotation(img, 90)
    assert out_90.shape == (3, 2, 3) and out_90.flags["C_CONTIGUOUS"]
    assert np.array_equal(out_90[0, 0], [20, 0, 0])
    assert np.array_equal(out_90[2, 0], [10, 0, 0])

    # -90 and 270 (90 CW): bottom-left moves to top-left; shape (2,3) -> (3,2)
    for deg in (-90, 270):
        out_cw = _apply_frame_rotation(img, deg)
        assert out_cw.shape == (3, 2, 3) and out_cw.flags["C_CONTIGUOUS"]
        assert np.array_equal(out_cw[0, 0], [30, 0, 0])
        assert np.array_equal(out_cw[0, 1], [10, 0, 0])

    # 180 and -180: bottom-right moves to top-left; shape (2,3) -> (2,3)
    for deg in (180, -180):
        out_180 = _apply_frame_rotation(img, deg)
        assert out_180.shape == (2, 3, 3) and out_180.flags["C_CONTIGUOUS"]
        assert np.array_equal(out_180[0, 0], [40, 0, 0])
        assert np.array_equal(out_180[1, 2], [10, 0, 0])


def test_iter_frames_applies_display_matrix_rotation(tmp_path):
    av = pytest.importorskip("av")

    mp4_path = tmp_path / "rotated_90.mp4"
    with av.open(str(mp4_path), mode="w") as out:
        s = out.add_stream("mpeg4", rate=30)
        s.width, s.height = 64, 32
        s.pix_fmt = "yuv420p"
        s.set_display_rotation(90)
        raw = np.zeros((32, 64, 3), dtype=np.uint8)
        raw[:, 32:] = [255, 255, 255]  # right half bright -> after 90 CCW, top half bright
        fr = av.VideoFrame.from_ndarray(raw, format="rgb24")
        for pkt in s.encode(fr):
            out.mux(pkt)
        for pkt in s.encode():
            out.mux(pkt)

    decoded = list(_iter_frames(mp4_path))
    assert len(decoded) == 1
    _fps, rgb = decoded[0]
    assert rgb.shape == (64, 32, 3) and rgb.flags["C_CONTIGUOUS"]
    assert rgb[:28].mean() > 200 and rgb[36:].mean() < 55


def _write_wav_av(path, samples: np.ndarray, sample_rate: int = 8000):
    import wave

    pcm = np.clip(samples, -1.0, 1.0)
    pcm_i16 = (pcm * 32767.0).astype("<i2")
    nch = 1 if pcm_i16.ndim == 1 else pcm_i16.shape[1]
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(nch)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm_i16.tobytes())


def _write_mp4_av(path, frames: list[np.ndarray], fps: int = 30):
    import av

    h, w, _ = frames[0].shape
    with av.open(str(path), mode="w") as out:
        s = out.add_stream("mpeg4", rate=fps)
        s.width, s.height = w, h
        s.pix_fmt = "yuv420p"
        for rgb in frames:
            fr = av.VideoFrame.from_ndarray(rgb, format="rgb24")
            for pkt in s.encode(fr):
                out.mux(pkt)
        for pkt in s.encode():
            out.mux(pkt)


def test_audio_envelope_valid_and_edge_errors(monkeypatch, tmp_path):
    pytest.importorskip("av")
    from video2mocap.face.sync import audio_envelope

    # Valid mono int16 wav (1 second at 8000 Hz)
    sr = 8000
    t = np.arange(sr) / sr
    sig = 0.5 * np.sin(2 * np.pi * 440.0 * t)
    wav_p = tmp_path / "tone.wav"
    _write_wav_av(wav_p, sig, sample_rate=sr)

    env = audio_envelope(wav_p)
    assert env.shape == (ENV_HZ,)
    assert np.all(np.isfinite(env))
    # RMS of 0.5*sin is ~0.3535
    assert np.median(env) == pytest.approx(0.5 / np.sqrt(2), rel=0.05)

    # Video without audio stream -> RuntimeError
    no_audio = tmp_path / "silent.mp4"
    _write_mp4_av(no_audio, [np.zeros((32, 32, 3), dtype=np.uint8)])
    with pytest.raises(RuntimeError, match="no audio track"):
        audio_envelope(no_audio)

    # Mocked low sample rate (< ENV_HZ) -> ValueError
    import av

    class _FakeStream:
        def __init__(self, rate):
            self.rate = rate

    class _FakeContainer:
        def __init__(self, rate, frames):
            self.streams = type("S", (), {"audio": [_FakeStream(rate)]})()
            self._frames = frames

        def __enter__(self):
            return self

        def __exit__(self, *_a):
            return False

        def decode(self, _s):
            return iter(self._frames)

    monkeypatch.setattr(av, "open", lambda _p: _FakeContainer(100, []))
    with pytest.raises(ValueError, match="below 200 Hz"):
        audio_envelope(tmp_path / "low_sr.wav")

    # Mocked empty audio chunks -> ValueError
    monkeypatch.setattr(av, "open", lambda _p: _FakeContainer(8000, []))
    with pytest.raises(ValueError, match="contains no samples"):
        audio_envelope(tmp_path / "empty_audio.wav")


def test_sync_offset_clap_audio_and_auto_fallback(monkeypatch, tmp_path):
    from video2mocap.face import sync

    ea = _env_with_clap(4, 1.0, seed=10)
    eb = _env_with_clap(4, 1.6, seed=11)
    envs = {"a.mp4": ea, "b.mp4": eb}
    monkeypatch.setattr(sync, "audio_envelope", lambda p: envs[str(p)])

    res_clap = sync.sync_offset("a.mp4", "b.mp4", method="clap")
    assert res_clap["method"] == "clap"
    assert abs(res_clap["offset_s"] - 0.6) < 0.02

    # Flat noise without clap: method="clap" raises, method="auto" falls back to audio cross-correlation
    rng = np.random.default_rng(7)
    speech = np.abs(np.convolve(rng.standard_normal(12 * ENV_HZ), np.ones(20) / 20, "same")) + 0.05
    envs["a_nocl.mp4"] = speech[200 : 200 + 6 * ENV_HZ]
    envs["b_nocl.mp4"] = speech[200 + int(0.4 * ENV_HZ) : 200 + int(0.4 * ENV_HZ) + 6 * ENV_HZ]

    with pytest.raises(RuntimeError, match="no clap found"):
        sync.sync_offset("a_nocl.mp4", "b_nocl.mp4", method="clap")

    res_auto = sync.sync_offset("a_nocl.mp4", "b_nocl.mp4", method="auto")
    assert res_auto["method"] == "audio"
    assert "clap_error" in res_auto
    assert abs(res_auto["offset_s"] - (-0.4)) < 0.02

    res_audio = sync.sync_offset("a_nocl.mp4", "b_nocl.mp4", method="audio")
    assert res_audio["method"] == "audio"
    assert abs(res_audio["offset_s"] - (-0.4)) < 0.02


def test_capture_face_with_fake_mediapipe(monkeypatch, tmp_path):
    pytest.importorskip("av")
    import sys
    import types

    from video2mocap.face import capture

    vid = tmp_path / "face.mp4"
    frames = [np.full((32, 32, 3), 120, dtype=np.uint8) for _ in range(15)]
    _write_mp4_av(vid, frames, fps=30)

    model_file = tmp_path / "face_landmarker.task"
    model_file.write_bytes(b"fake-model")
    monkeypatch.setattr(capture, "model_path", lambda: model_file)

    class _Cat:
        def __init__(self, name, score):
            self.category_name = name
            self.score = score

    def _install_fake_mp(return_faces: bool):
        call_idx = {"n": 0}

        class _FakeLM:
            def __enter__(self):
                return self

            def __exit__(self, *_a):
                return False

            def detect_for_video(self, _img, _ts):
                i = call_idx["n"]
                call_idx["n"] += 1
                if not return_faces or i == 5:  # simulate a 1-frame dropout at frame 5
                    return types.SimpleNamespace(face_blendshapes=[], facial_transformation_matrixes=[])
                bs = [_Cat("_neutral", 0.9), _Cat("jawOpen", min(1.0, i / 15.0)), _Cat("eyeBlinkLeft", 0.2)]
                return types.SimpleNamespace(face_blendshapes=[bs], facial_transformation_matrixes=[np.eye(4)])

        vision_mod = types.SimpleNamespace(
            FaceLandmarkerOptions=lambda **kw: kw,
            RunningMode=types.SimpleNamespace(VIDEO="VIDEO"),
            FaceLandmarker=types.SimpleNamespace(create_from_options=lambda _opts: _FakeLM()),
        )
        tasks_python = types.ModuleType("mediapipe.tasks.python")
        tasks_python.BaseOptions = lambda **kw: kw
        tasks_python.vision = vision_mod
        tasks_mod = types.ModuleType("mediapipe.tasks")
        tasks_mod.python = tasks_python
        mp_mod = types.ModuleType("mediapipe")
        mp_mod.Image = lambda **kw: kw
        mp_mod.ImageFormat = types.SimpleNamespace(SRGB="SRGB")
        mp_mod.tasks = tasks_mod

        monkeypatch.setitem(sys.modules, "mediapipe", mp_mod)
        monkeypatch.setitem(sys.modules, "mediapipe.tasks", tasks_mod)
        monkeypatch.setitem(sys.modules, "mediapipe.tasks.python", tasks_python)

    _install_fake_mp(return_faces=True)
    take = capture.capture_face(vid)
    assert take.names == ["jawOpen", "eyeBlinkLeft"]
    assert take.num_frames == 15
    assert not take.valid[5] and take.valid[0] and take.valid[14]
    assert np.all(np.isfinite(take.curves))
    assert np.all(np.isfinite(take.head_rot))

    # FaceTake save/load round-trip
    out_npz = tmp_path / "take.npz"
    take.save(out_npz)
    loaded = FaceTake.load(out_npz)
    assert loaded.names == take.names
    assert np.allclose(loaded.curves, take.curves)
    assert np.allclose(loaded.head_rot, take.head_rot)

    # No face found raises RuntimeError
    _install_fake_mp(return_faces=False)
    with pytest.raises(RuntimeError, match="no face found"):
        capture.capture_face(vid)


def test_capture_face_from_track_uses_head_depth_not_hips(monkeypatch, tmp_path):
    pytest.importorskip("av")
    import json

    from video2mocap.face import capture

    def _run_case(hips_z: float, head_z: float) -> np.ndarray:
        case_dir = tmp_path / f"case_{hips_z}_{head_z}"
        tdir = case_dir / "track_00"
        tdir.mkdir(parents=True)

        T = 3
        names = ["Hips", "Head", "HeadEnd"]
        parents = np.array([-1, 0, 1])
        # Position Head relative to Hips along Z so Hips and Head can sit on opposite sides of z=0
        dz = head_z - hips_z
        offsets = np.array([[0.0, 0.0, 0.0], [0.0, 0.5, dz], [0.0, 0.2, 0.0]])
        root_pos = np.tile([0.0, 0.0, hips_z], (T, 1))
        K = np.tile(np.array([[100.0, 0.0, 64.0], [0.0, 100.0, 64.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
        R = np.tile(np.eye(3), (T, 1, 1))
        t = np.zeros((T, 3))

        np.savez(
            tdir / "motion_raw.npz",
            joint_names=np.array(names),
            parents=parents,
            offsets=offsets,
            rest_rot=quat.identity((3,)),
            bvh_local=quat.identity((T, 3)),
            root_pos=root_pos,
            fps=30.0,
            frame_start=0,
            frame_end=T - 1,
            track_id=0,
            kp2d=np.zeros((T, 3, 3)),
            K=K,
            cam_R=R,
            cam_t=t,
        )
        # Bright video clip so cropped frames are clearly distinguishable from black fallback
        bright = [np.full((128, 128, 3), 220, dtype=np.uint8) for _ in range(T)]
        _write_mp4_av(tdir / "clip.mp4", bright, fps=30)

        run_meta = {"tracks": [{"dir": "track_00", "start": 0, "end": T - 1}]}
        (case_dir / "run.json").write_text(json.dumps(run_meta), encoding="utf-8")

        crop_means = []

        def fake_capture_face(crop_video, **_kw):
            for _fps, rgb in _iter_frames(crop_video):
                crop_means.append(float(rgb.mean()))
            return FaceTake(
                30.0, ["jawOpen"], np.zeros((T, 1), dtype=np.float32), quat.identity((T,)), np.ones(T, bool)
            )

        monkeypatch.setattr(capture, "capture_face", fake_capture_face)
        take = capture.capture_face_from_track(case_dir, person=0, crop_px=64)
        assert take.meta["from_track"] == "track_00"
        assert take.meta["crop_px"] == 64
        return np.array(crop_means)

    # Head in front (z > 0), Hips behind (z < 0): must crop bright video, NOT black fallback
    means_head_visible = _run_case(hips_z=-1.0, head_z=2.0)
    assert means_head_visible.mean() > 150.0

    # Hips in front (z > 0), Head behind (z < 0): must emit black fallback, NOT crop
    means_head_behind = _run_case(hips_z=2.0, head_z=-1.0)
    assert means_head_behind.mean() < 15.0


def test_resample_take_edge_errors_and_attach_face(tmp_path):
    import csv
    import json

    from video2mocap.face.attach import attach_face

    # Empty take -> ValueError
    empty_take = FaceTake(30.0, ["jawOpen"], np.zeros((0, 1), dtype=np.float32), quat.identity((0,)), np.zeros(0, bool))
    with pytest.raises(ValueError, match="at least one frame"):
        resample_take(empty_take, np.array([0.0]))

    # Non-positive fps -> ValueError
    bad_fps_take = FaceTake(0.0, ["jawOpen"], np.zeros((3, 1), dtype=np.float32), quat.identity((3,)), np.ones(3, bool))
    with pytest.raises(ValueError, match="fps must be positive"):
        resample_take(bad_fps_take, np.array([0.0]))

    # Direct attach_face test
    run_dir = tmp_path / "run"
    tdir = run_dir / "track_00"
    tdir.mkdir(parents=True)
    (run_dir / "run.json").write_text(
        json.dumps({"fps": 30.0, "tracks": [{"dir": "track_00", "start": 0, "end": 9}]}),
        encoding="utf-8",
    )

    T = 15
    curves = np.stack([np.linspace(0.0, 1.0, T), np.linspace(1.0, 0.0, T)], axis=1).astype(np.float32)
    take = FaceTake(
        30.0, ["jawOpen", "eyeBlinkLeft"], curves, quat.identity((T,)), np.ones(T, bool), {"source": "f.mp4"}
    )
    take_p = tmp_path / "take.npz"
    take.save(take_p)

    out_p = attach_face(run_dir, person=0, take_path=take_p, offset_s=0.0, time_scale=1.0)
    assert out_p == tdir / "face.npz"
    assert out_p.exists()
    d = np.load(out_p, allow_pickle=False)
    assert list(d["names"]) == ["jawOpen", "eyeBlinkLeft"]
    assert d["curves"].shape == (10, 2)
    assert d["head_additive"].shape == (10, 4)
    assert d["valid"].all()

    csv_p = tdir / "face_curves.csv"
    assert csv_p.exists()
    with open(csv_p, newline="", encoding="utf-8") as f:
        rows = list(csv.reader(f))
    assert rows[0] == ["frame", "jawOpen", "eyeBlinkLeft"]
    assert len(rows) == 11
