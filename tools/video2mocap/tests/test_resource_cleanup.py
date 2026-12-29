"""Unit tests verifying deterministic file/archive/video handle closure and temp cleanup."""

from __future__ import annotations

import importlib.util
import io
import json
import sys
import types
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest
from PIL import Image
from synth import walk

from video2mocap import quat
from video2mocap.backends.gemx import load_track
from video2mocap.face import capture as face_capture
from video2mocap.face.capture import FaceTake, capture_face_from_track, model_path
from video2mocap.face.godot_export import _load_face_data
from video2mocap.motion import Motion
from video2mocap.qa.review import Camera
from video2mocap.scan import clean as scan_clean
from video2mocap.scan import pipeline as scan_pipeline
from video2mocap.viewer import export as viewer_export

RUNNER_PATH = Path(__file__).resolve().parents[1] / "backends" / "gemx" / "v2m_gemx_runner.py"


class _SpyNpz:
    """Proxy around NpzFile that records context-manager exit and close status."""

    def __init__(self, inner):
        self._inner = inner
        self.exited = False

    def __enter__(self):
        self._inner.__enter__()
        return self

    def __exit__(self, exc_type, exc, tb):
        self.exited = True
        return self._inner.__exit__(exc_type, exc, tb)

    def __getitem__(self, key):
        return self._inner[key]

    @property
    def files(self):
        return self._inner.files

    @property
    def is_closed(self) -> bool:
        return self.exited and self._inner.fid is None

    def close(self) -> None:
        self._inner.close()


class _SpyImage:
    """Proxy around a PIL Image that records context-manager exit / close."""

    def __init__(self, inner):
        self._inner = inner
        self.exited = False

    def __enter__(self):
        self._inner.__enter__()
        return self._inner

    def __exit__(self, exc_type, exc, tb):
        self.exited = True
        return self._inner.__exit__(exc_type, exc, tb)

    @property
    def is_closed(self) -> bool:
        return self.exited and getattr(self._inner, "fp", None) is None


def _spy_np_load(monkeypatch) -> list[_SpyNpz]:
    opened: list[_SpyNpz] = []
    real_load = np.load

    def tracked_load(*args, **kwargs):
        spy = _SpyNpz(real_load(*args, **kwargs))
        opened.append(spy)
        return spy

    monkeypatch.setattr(np, "load", tracked_load)
    return opened


def _spy_image_open(monkeypatch) -> list[_SpyImage]:
    opened: list[_SpyImage] = []
    real_open = Image.open

    def tracked_open(*args, **kwargs):
        spy = _SpyImage(real_open(*args, **kwargs))
        opened.append(spy)
        return spy

    monkeypatch.setattr(Image, "open", tracked_open)
    return opened


def _write_fake_track(track_dir: Path, names: list[str] | None = None, num_frames: int = 4) -> None:
    if names is None:
        m = walk(seconds=0.5)
        sk = m.skeleton
        T = m.num_frames
        local_rot = m.local_rot
        root_pos = m.root_pos
        sk_names, parents, offsets, rest_rot = sk.names, sk.parents, sk.offsets, quat.identity((sk.num_joints,))
    else:
        T = num_frames
        J = len(names)
        sk_names = names
        parents = np.array([-1] + list(range(J - 1)), dtype=int)
        offsets = np.array([[0.0, 0.3 * j, 0.0] for j in range(J)], dtype=float)
        rest_rot = quat.identity((J,))
        local_rot = quat.identity((T, J))
        root_pos = np.zeros((T, 3), dtype=float)
    K = np.tile(np.array([[500.0, 0.0, 32.0], [0.0, 500.0, 32.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile([0.0, 0.0, 3.0], (T, 1))
    np.savez(
        track_dir / "motion_raw.npz",
        joint_names=np.array(sk_names),
        parents=parents,
        offsets=offsets,
        rest_rot=rest_rot,
        bvh_local=local_rot,
        root_pos=root_pos,
        fps=30.0,
        frame_start=0,
        frame_end=T - 1,
        track_id=0,
        kp2d=np.zeros((T, len(sk_names), 3)),
        K=K,
        cam_R=R,
        cam_t=t,
    )


def _load_gemx_runner(monkeypatch):
    """Import v2m_gemx_runner.py in isolation with lightweight torch stubs."""

    class _FakeNoGrad:
        def __enter__(self):
            return None

        def __exit__(self, *args):
            return False

    class _FakeTensor:
        def __init__(self, arr):
            self._arr = np.asarray(arr, dtype=np.float32)

        def __getitem__(self, idx):
            return _FakeTensor(self._arr[idx])

        def detach(self):
            return self

        def cpu(self):
            return self

        def numpy(self):
            return self._arr

    fake_torch = types.ModuleType("torch")
    fake_torch.Tensor = _FakeTensor
    fake_torch.float32 = np.float32
    fake_torch.cuda = SimpleNamespace(is_available=lambda: False, empty_cache=lambda: None)
    fake_torch.no_grad = lambda: _FakeNoGrad()
    fake_torch.as_tensor = lambda x, dtype=None: _FakeTensor(x)
    monkeypatch.setitem(sys.modules, "torch", fake_torch)

    spec = importlib.util.spec_from_file_location("v2m_gemx_runner_under_test", RUNNER_PATH)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# ------------------------------------------------------------------ np.load handle closure (6 package sites)
def test_package_npz_loaders_close_handles(monkeypatch, tmp_path):
    opened = _spy_np_load(monkeypatch)

    # 1. Motion.load
    m = walk(seconds=0.5)
    m_path = tmp_path / "motion.npz"
    m.save(m_path)
    Motion.load(m_path)

    # 2. FaceTake.load & 3. face.godot_export._load_face_data
    take = FaceTake(
        fps=30.0,
        names=["jawOpen", "eyeBlinkLeft"],
        curves=np.zeros((4, 2), dtype=np.float32),
        head_rot=quat.identity((4,)),
        valid=np.ones(4, dtype=bool),
        meta={"source": "test"},
    )
    f_path = tmp_path / "face.npz"
    take.save(f_path)
    FaceTake.load(f_path)
    _load_face_data(f_path)

    # 4. Camera.load
    cam = Camera(
        K=np.tile(np.eye(3), (2, 1, 1)),
        R=np.tile(np.eye(3), (2, 1, 1)),
        t=np.zeros((2, 3)),
    )
    cam_path = tmp_path / "cam.npz"
    cam.save(cam_path)
    Camera.load(cam_path)

    # 5. backends.gemx.load_track
    tdir = tmp_path / "run" / "track_00"
    tdir.mkdir(parents=True)
    _write_fake_track(tdir)
    load_track(tdir)

    # 6. viewer.export.build_viewer_data (reads clean.npz, motion_raw.npz, face.npz)
    m.save(tdir / "clean.npz")
    take.save(tdir / "face.npz")
    video = tmp_path / "input.mp4"
    video.write_bytes(b"fake")
    (tmp_path / "run" / "run.json").write_text(
        json.dumps(
            {
                "video": str(video),
                "fps": 30.0,
                "frames": m.num_frames,
                "width": 640,
                "height": 480,
                "tracks": [{"dir": "track_00", "start": 0, "end": m.num_frames - 1}],
            }
        ),
        encoding="utf-8",
    )
    viewer_export.build_viewer_data(tmp_path / "run")

    assert len(opened) == 8  # 5 direct + 3 inside build_viewer_data
    assert all(spy.is_closed for spy in opened)


# ------------------------------------------------------------------ PIL.Image.open handle closure (5 sites)
def test_scan_pipeline_and_clean_close_pil_images(monkeypatch, tmp_path):
    opened = _spy_image_open(monkeypatch)
    rng = np.random.default_rng(7)

    # scan.pipeline.ingest (2 Image.open sites per image)
    photos = tmp_path / "photos"
    photos.mkdir()
    for i in range(3):
        arr = rng.integers(0, 256, size=(64, 64, 3), dtype=np.uint8)
        Image.fromarray(arr, mode="RGB").save(photos / f"img_{i}.png")
    scan_pipeline.ingest(photos, tmp_path / "ingested", max_images=3, max_side=64)
    assert len(opened) == 6
    assert all(spy.is_closed for spy in opened)

    # scan.clean.composite (2 Image.open sites: orig + edited)
    opened.clear()
    monkeypatch.setattr(scan_clean, "_align", lambda orig, ed: ed)
    orig_p, ed_p = tmp_path / "orig.png", tmp_path / "ed.png"
    arr = np.full((32, 32, 3), 120, dtype=np.uint8)
    Image.fromarray(arr, mode="RGB").save(orig_p)
    Image.fromarray(arr, mode="RGB").save(ed_p)
    scan_clean.composite(orig_p, ed_p, tmp_path / "out.jpg", tmp_path / "mask.png")
    assert len(opened) == 2
    assert all(spy.is_closed for spy in opened)

    # scan.pipeline.scan with clean=True (1 Image.open site per mask)
    opened.clear()

    def fake_clean_folder(images_dir, out_dir):
        (out_dir / "images_clean").mkdir(exist_ok=True)
        (out_dir / "masks").mkdir(exist_ok=True)
        report = {}
        for p in sorted(images_dir.glob("*.jpg")):
            Image.fromarray(np.zeros((16, 16), dtype=np.uint8)).save(out_dir / "masks" / f"{p.stem}.png")
            (out_dir / "images_clean" / p.name).write_bytes(p.read_bytes())
            report[p.name] = {"edited_area": 0.1}
        return report

    def fake_run(cmd, log, cwd=None):
        if "TextureMesh" in str(cmd[0]):
            out_obj = cmd[cmd.index("-o") + 1]
            out_obj.write_text("v 0 0 0\nf 1 1 1\n", encoding="utf-8")

    monkeypatch.setattr(scan_clean, "clean_folder", fake_clean_folder)
    monkeypatch.setattr(scan_pipeline, "tool", lambda name: f"/fake/{name}")
    monkeypatch.setattr(scan_pipeline, "_sfm_stats", lambda *_a: {})
    monkeypatch.setattr(scan_pipeline, "run", fake_run)
    scan_pipeline.scan(photos, tmp_path / "scan_out", cfg=scan_pipeline.ScanConfig(refine=False, clean=True))
    assert len(opened) == 9  # 6 from ingest + 3 from mask inversion
    assert all(spy.is_closed for spy in opened)


# ------------------------------------------------------------------ v2m_gemx_runner (3 np.load + 2 VideoCapture)
def test_gemx_runner_closes_npz_and_releases_video_capture(monkeypatch, tmp_path):
    runner = _load_gemx_runner(monkeypatch)
    opened_npz = _spy_np_load(monkeypatch)

    captures: list = []

    class FakeVideoCapture:
        def __init__(self, path, fail_get: bool = False):
            self.path = path
            self.fail_get = fail_get
            self.released = False
            captures.append(self)

        def get(self, _prop):
            if self.fail_get:
                raise RuntimeError("broken video stream")
            return 25.0

        def release(self):
            self.released = True

    fake_cv2 = types.ModuleType("cv2")
    fake_cv2.CAP_PROP_FPS = 5
    fake_cv2.VideoCapture = lambda path: FakeVideoCapture(path)
    monkeypatch.setitem(sys.modules, "cv2", fake_cv2)

    # Stub gem.* and tqdm for track_all()
    gem_mod = types.ModuleType("gem")
    gem_utils = types.ModuleType("gem.utils")
    video_io = types.ModuleType("gem.utils.video_io_utils")
    video_io.read_video_np = lambda _v: np.zeros((2, 16, 16, 3), dtype=np.uint8)

    class _FakeByteTracker:
        def update(self, _boxes, _scores):
            return []

    yolox = types.ModuleType("gem.utils.yolox_detector")
    yolox.ByteTracker = _FakeByteTracker
    yolox.YOLOXDetector = lambda: None

    fake_tqdm = types.ModuleType("tqdm")
    fake_tqdm.tqdm = lambda it, **_kw: it

    monkeypatch.setitem(sys.modules, "gem", gem_mod)
    monkeypatch.setitem(sys.modules, "gem.utils", gem_utils)
    monkeypatch.setitem(sys.modules, "gem.utils.video_io_utils", video_io)
    monkeypatch.setitem(sys.modules, "gem.utils.yolox_detector", yolox)
    monkeypatch.setitem(sys.modules, "tqdm", fake_tqdm)

    # 1. track_all: releases VideoCapture and closes detections cache npz
    cache_path = tmp_path / "detections.npz"
    dets = np.empty(2, dtype=object)
    dets[0] = (np.zeros((0, 4), np.float32), np.zeros((0,), np.float32))
    dets[1] = (np.zeros((0, 4), np.float32), np.zeros((0,), np.float32))
    np.savez(cache_path, dets=dets)
    tracks, T, W, H, fps = runner.track_all("clip.mp4", min_frames=1, max_people=2, cache=cache_path)
    assert (tracks, T, W, H, fps) == ({}, 2, 16, 16, 25.0)
    assert len(captures) == 1 and captures[0].released
    assert len(opened_npz) == 1 and opened_npz[0].is_closed

    # 1b. track_all releases VideoCapture even when get() raises
    fake_cv2.VideoCapture = lambda path: FakeVideoCapture(path, fail_get=True)
    with pytest.raises(RuntimeError, match="broken video stream"):
        runner.track_all("clip.mp4", min_frames=1, max_people=2, cache=None)
    assert len(captures) == 2 and captures[1].released
    fake_cv2.VideoCapture = lambda path: FakeVideoCapture(path)

    # 2. soma_motion: closes SOMA_neutral.npz
    bvh_path = tmp_path / "soma.bvh"
    bvh_path.write_text(
        "HIERARCHY\nROOT Root {\n  JOINT Hips {\n    End Site {\n    }\n  }\n}\nMOTION\n",
        encoding="utf-8",
    )
    monkeypatch.setattr(runner, "SOMA_BVH", bvh_path)
    assets_dir = tmp_path / "soma_assets"
    assets_dir.mkdir()
    np.savez(assets_dir / "SOMA_neutral.npz", t_pose_world=np.tile(np.eye(4), (2, 1, 1)))

    soma_mod = types.ModuleType("soma")
    soma_assets = types.ModuleType("soma.assets")
    soma_assets.get_assets_dir = lambda: str(assets_dir)
    soma_utils = types.ModuleType("gem.utils.soma_utils")
    soma_layer_mod = types.ModuleType("gem.utils.soma_utils.soma_layer")

    class _FakeSomaLayer:
        def __init__(self, **_kw):
            pass

        def get_skeleton(self, _ident, _scale):
            return sys.modules["torch"].as_tensor(np.zeros((1, 1, 3), dtype=np.float32))

    soma_layer_mod.SomaLayer = _FakeSomaLayer
    monkeypatch.setitem(sys.modules, "soma", soma_mod)
    monkeypatch.setitem(sys.modules, "soma.assets", soma_assets)
    monkeypatch.setitem(sys.modules, "gem.utils.soma_utils", soma_utils)
    monkeypatch.setitem(sys.modules, "gem.utils.soma_utils.soma_layer", soma_layer_mod)
    monkeypatch.chdir(tmp_path)

    sm = runner.soma_motion(
        {
            "identity_coeffs": np.zeros((1, 10), dtype=np.float32),
            "scale_params": np.zeros((1, 3), dtype=np.float32),
            "global_orient": np.zeros((2, 3), dtype=np.float32),
            "body_pose": np.zeros((2, 0), dtype=np.float32),
            "transl": np.zeros((2, 3), dtype=np.float32),
        }
    )
    assert list(sm["joint_names"]) == ["Hips"]
    assert len(opened_npz) == 2 and opened_npz[1].is_closed

    # 3a. main (cached tracks.npz): closes tracks.npz
    out_cached = tmp_path / "out_cached"
    out_cached.mkdir()
    np.savez(out_cached / "tracks.npz", tracks=np.array({}, dtype=object), info=np.array([2, 16, 16, 25.0]))
    monkeypatch.setattr(
        sys, "argv", ["v2m_gemx_runner.py", "--video", str(tmp_path / "v.mp4"), "--out", str(out_cached)]
    )
    runner.main()
    assert len(opened_npz) == 3 and opened_npz[2].is_closed

    # 3b. main (uncached): releases VideoCapture on both success and failure
    out_fresh = tmp_path / "out_fresh"
    monkeypatch.setattr(runner, "track_all", lambda *_a, **_kw: ({}, 2, 16, 16, 25.0))
    monkeypatch.setattr(
        sys, "argv", ["v2m_gemx_runner.py", "--video", str(tmp_path / "v.mp4"), "--out", str(out_fresh)]
    )
    runner.main()
    assert len(captures) == 3 and captures[2].released

    out_err = tmp_path / "out_err"
    fake_cv2.VideoCapture = lambda path: FakeVideoCapture(path, fail_get=True)
    monkeypatch.setattr(sys, "argv", ["v2m_gemx_runner.py", "--video", str(tmp_path / "v.mp4"), "--out", str(out_err)])
    with pytest.raises(RuntimeError, match="broken video stream"):
        runner.main()
    assert len(captures) == 4 and captures[3].released


# ------------------------------------------------------------------ capture_face_from_track temp crop cleanup
def _setup_face_track(tmp_path: Path) -> tuple[Path, Path]:
    av = pytest.importorskip("av")
    run_dir = tmp_path / "run"
    tdir = run_dir / "track_00"
    tdir.mkdir(parents=True)
    _write_fake_track(tdir, names=["Hips", "Head", "HeadEnd"], num_frames=2)
    (run_dir / "run.json").write_text(
        json.dumps({"tracks": [{"dir": "track_00", "start": 0, "end": 1}]}),
        encoding="utf-8",
    )
    clip = tdir / "clip.mp4"
    with av.open(str(clip), mode="w") as out:
        s = out.add_stream("mpeg4", rate=30)
        s.width, s.height = 64, 64
        s.pix_fmt = "yuv420p"
        raw = np.full((64, 64, 3), 128, dtype=np.uint8)
        for _ in range(2):
            for pkt in s.encode(av.VideoFrame.from_ndarray(raw, format="rgb24")):
                out.mux(pkt)
        for pkt in s.encode():
            out.mux(pkt)
    return run_dir, tdir


def test_capture_face_from_track_removes_temp_crops_on_success(monkeypatch, tmp_path):
    run_dir, tdir = _setup_face_track(tmp_path)
    seen_during_call: list[bool] = []

    def fake_capture_face(video, **_kw):
        seen_during_call.append(Path(video).exists())
        return FaceTake(
            fps=30.0,
            names=["jawOpen"],
            curves=np.zeros((2, 1), dtype=np.float32),
            head_rot=quat.identity((2,)),
            valid=np.ones(2, dtype=bool),
            meta={},
        )

    monkeypatch.setattr(face_capture, "capture_face", fake_capture_face)
    take = capture_face_from_track(run_dir, person=0, crop_px=32)

    assert seen_during_call == [True]
    assert take.meta["from_track"] == "track_00"
    assert not (tdir / "face_crops.mp4").exists()


def test_capture_face_from_track_removes_temp_crops_on_failure(monkeypatch, tmp_path):
    run_dir, tdir = _setup_face_track(tmp_path)

    def failing_capture_face(video, **_kw):
        assert Path(video).exists()
        raise RuntimeError("no face found")

    monkeypatch.setattr(face_capture, "capture_face", failing_capture_face)
    with pytest.raises(RuntimeError, match="no face found"):
        capture_face_from_track(run_dir, person=0, crop_px=32)

    assert not (tdir / "face_crops.mp4").exists()


# ------------------------------------------------------------------ model_path atomic download & recovery
def test_model_path_downloads_atomically_with_timeout(monkeypatch, tmp_path):
    fake_home = tmp_path / "home"
    fake_home.mkdir()
    monkeypatch.setattr(face_capture.Path, "home", classmethod(lambda cls: fake_home))
    # Point __file__ inside tmp_path so no repo-local models/face_landmarker.task shadows the cache
    monkeypatch.setattr(face_capture, "__file__", str(tmp_path / "a" / "b" / "c" / "d" / "capture.py"))

    payload = b"fake-mediapipe-landmarker-model-bytes"
    seen_timeouts: list[float | None] = []
    responses: list = []

    class FakeResponse(io.BytesIO):
        def __init__(self, data: bytes):
            super().__init__(data)
            self.exited = False
            responses.append(self)

        def __enter__(self):
            return self

        def __exit__(self, *args):
            self.exited = True
            self.close()
            return False

    def fake_urlopen(url, timeout=None):
        assert url == face_capture.MODEL_URL
        seen_timeouts.append(timeout)
        return FakeResponse(payload)

    monkeypatch.setattr(face_capture.urllib.request, "urlopen", fake_urlopen)

    result = model_path()
    expected = fake_home / ".cache" / "video2mocap" / "face_landmarker.task"
    assert result == expected
    assert expected.read_bytes() == payload
    assert seen_timeouts == [face_capture.MODEL_DOWNLOAD_TIMEOUT_S]
    assert seen_timeouts[0] is not None and seen_timeouts[0] > 0
    assert responses[0].exited is True
    assert list(expected.parent.iterdir()) == [expected]


def test_model_path_interrupted_download_leaves_no_partial_file(monkeypatch, tmp_path):
    fake_home = tmp_path / "home"
    fake_home.mkdir()
    monkeypatch.setattr(face_capture.Path, "home", classmethod(lambda cls: fake_home))
    monkeypatch.setattr(face_capture, "__file__", str(tmp_path / "a" / "b" / "c" / "d" / "capture.py"))

    class PartialFailureResponse:
        def __init__(self):
            self.calls = 0
            self.exited = False

        def read(self, _size=-1):
            self.calls += 1
            if self.calls == 1:
                return b"partial-bytes"
            raise TimeoutError("network interrupted mid-stream")

        def __enter__(self):
            return self

        def __exit__(self, *args):
            self.exited = True
            return False

    resp = PartialFailureResponse()
    monkeypatch.setattr(face_capture.urllib.request, "urlopen", lambda _url, timeout=None: resp)

    with pytest.raises(TimeoutError, match="network interrupted"):
        model_path()

    cache_dir = fake_home / ".cache" / "video2mocap"
    assert resp.exited is True
    assert not (cache_dir / "face_landmarker.task").exists()
    assert list(cache_dir.iterdir()) == []
