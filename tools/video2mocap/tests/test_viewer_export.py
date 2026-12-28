import json

import numpy as np
import pytest
from synth import walk

from video2mocap import quat
from video2mocap.viewer import export


def _setup_run_dir(tmp_path):
    run_dir = tmp_path / "run"
    tdir = run_dir / "track_00"
    tdir.mkdir(parents=True)

    video = tmp_path / "input.mp4"
    video.write_bytes(b"fake-video")

    m = walk(seconds=0.5)
    m.contacts = {"LeftToeBase": np.ones(m.num_frames, dtype=bool)}
    m.meta["history"] = [{"op": "place_on_ground", "shift": [0.0, -0.05, 0.0]}]
    m.save(tdir / "clean.npz")

    sk = m.skeleton
    T = m.num_frames
    K = np.tile(np.array([[1000.0, 0.0, 640.0], [0.0, 1000.0, 360.0], [0.0, 0.0, 1.0]]), (T, 1, 1))
    R = np.tile(np.eye(3), (T, 1, 1))
    t = np.tile([0.0, 0.0, 5.0], (T, 1))
    np.savez(
        tdir / "motion_raw.npz",
        joint_names=np.array(sk.names),
        parents=sk.parents,
        offsets=sk.offsets,
        rest_rot=quat.identity((sk.num_joints,)),
        bvh_local=m.local_rot,
        root_pos=m.root_pos,
        fps=30.0,
        frame_start=0,
        frame_end=T - 1,
        track_id=0,
        kp2d=np.zeros((T, sk.num_joints, 3)),
        K=K,
        cam_R=R,
        cam_t=t,
    )
    np.savez(
        tdir / "face.npz",
        names=np.array(["jawOpen", "eyeBlinkLeft"]),
        curves=np.zeros((T, 2), dtype=float),
        valid=np.ones(T, dtype=bool),
    )
    (tdir / "metrics.json").write_text(json.dumps({"final": {"foot_skate_cm_s_mean": 0.4}}), encoding="utf-8")
    (tdir / "edits.json").write_text(json.dumps([]), encoding="utf-8")

    run_meta = {
        "video": str(video),
        "fps": 30.0,
        "frames": T,
        "width": 1280,
        "height": 720,
        "tracks": [{"dir": "track_00", "start": 0, "end": T - 1}],
    }
    (run_dir / "run.json").write_text(json.dumps(run_meta), encoding="utf-8")
    return run_dir, tdir


def test_source_video_copies_and_handles_missing_wsl_path(tmp_path):
    run_dir = tmp_path / "run"
    run_dir.mkdir()
    src = tmp_path / "clip.mov"
    src.write_bytes(b"mov-bytes")

    name = export._source_video({"video": str(src)}, run_dir)
    assert name == "source.mov"
    assert (run_dir / "source.mov").read_bytes() == b"mov-bytes"

    name_wsl = export._source_video({"video": "/mnt/c/nonexistent/test.mp4"}, run_dir)
    assert name_wsl == "source.mp4"


def test_build_viewer_data_writes_viewer_json_and_index_html(tmp_path):
    run_dir, _tdir = _setup_run_dir(tmp_path)
    out = export.build_viewer_data(run_dir)

    assert out == run_dir / "viewer.json"
    assert (run_dir / "index.html").exists()
    assert (run_dir / "source.mp4").exists()
    assert (run_dir / "vendor" / "three.module.js").is_file()
    assert (run_dir / "vendor" / "controls" / "OrbitControls.js").is_file()
    assert (run_dir / "vendor" / "controls" / "TransformControls.js").is_file()
    assert (run_dir / "vendor" / "LICENSE").is_file()

    data = json.loads(out.read_text(encoding="utf-8"))
    assert data["video"] == "source.mp4"
    assert len(data["people"]) == 1
    person = data["people"][0]
    assert person["track"] == "track_00"
    assert person["name"] == "Person 1"
    assert person["cam"]["shift"] == [0.0, -0.05, 0.0]
    assert person["face"]["names"] == ["jawOpen", "eyeBlinkLeft"]
    assert person["metrics"] == {"foot_skate_cm_s_mean": 0.4}

    html = (run_dir / "index.html").read_text(encoding="utf-8")
    assert '<html lang="en">' in html
    assert "./vendor/three.module.js" in html
    assert "./vendor/" in html
    assert "cdn.jsdelivr.net" not in html
    for spanish in ("Persona", "Transición", "Guardar", "Deshacer", "Selección", "monigotes", "fotograma"):
        assert spanish not in html


def test_save_edits_persists_files_and_rejects_invalid_tracks(tmp_path):
    run_dir, tdir = _setup_run_dir(tmp_path)
    edits = [{"op": "rotate", "joint": "LeftForeArm", "frames": [0, 4], "euler_deg": [0, 0, 15], "falloff": 2}]
    res = export.save_edits(run_dir, "track_00", edits)

    assert res == {"ok": True, "edits": 1, "files": ["edits.json", "edited.npz", "edited.bvh"]}
    assert (tdir / "edits.json").exists()
    assert (tdir / "edited.npz").exists()
    assert (tdir / "edited.bvh").exists()

    with pytest.raises(ValueError, match="unknown track"):
        export.save_edits(run_dir, "../outside", [])
    with pytest.raises(ValueError, match="unknown track"):
        export.save_edits(run_dir, "nonexistent", [])


def test_serve_http_post_api_edits_and_error_responses(monkeypatch, tmp_path):
    import http.server
    import threading
    import urllib.error
    import urllib.request

    run_dir, tdir = _setup_run_dir(tmp_path)
    started = threading.Event()
    holder = {}
    real_server_cls = http.server.ThreadingHTTPServer

    class CapturingServer(real_server_cls):
        def __init__(self, server_address, handler_cls):
            super().__init__(server_address, handler_cls)
            holder["httpd"] = self
            started.set()

    monkeypatch.setattr(http.server, "ThreadingHTTPServer", CapturingServer)

    thread = threading.Thread(
        target=export.serve, args=(run_dir,), kwargs={"port": 0, "open_browser": False}, daemon=True
    )
    thread.start()
    assert started.wait(timeout=5.0)
    httpd = holder["httpd"]
    port = httpd.server_address[1]
    base_url = f"http://127.0.0.1:{port}"

    try:
        # GET /index.html and vendored Three.js modules succeed
        with urllib.request.urlopen(f"{base_url}/index.html", timeout=5) as resp:
            assert resp.status == 200
            html_body = resp.read().decode("utf-8")
            assert "cdn.jsdelivr.net" not in html_body

        for rel_path in (
            "vendor/three.module.js",
            "vendor/controls/OrbitControls.js",
            "vendor/controls/TransformControls.js",
            "vendor/LICENSE",
        ):
            with urllib.request.urlopen(f"{base_url}/{rel_path}", timeout=5) as resp:
                assert resp.status == 200
                assert len(resp.read()) > 0

        # Valid POST /api/edits persists edits and returns 200 JSON
        payload = json.dumps(
            {
                "track": "track_00",
                "edits": [{"op": "offset_root", "frames": [0, 3], "delta_m": [0.0, 0.02, 0.0]}],
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            f"{base_url}/api/edits",
            data=payload,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=5) as resp:
            assert resp.status == 200
            body = json.loads(resp.read().decode("utf-8"))
            assert body == {"ok": True, "edits": 1, "files": ["edits.json", "edited.npz", "edited.bvh"]}
        assert (tdir / "edited.npz").exists()
        assert (tdir / "edited.bvh").exists()

        # Invalid track returns 400 JSON error
        bad_track_req = urllib.request.Request(
            f"{base_url}/api/edits",
            data=json.dumps({"track": "../escape", "edits": []}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with pytest.raises(urllib.error.HTTPError) as exc_info:
            urllib.request.urlopen(bad_track_req, timeout=5)
        assert exc_info.value.code == 400
        err_body = json.loads(exc_info.value.read().decode("utf-8"))
        assert err_body["ok"] is False and "unknown track" in err_body["error"]

        # Malformed JSON returns 400 JSON error
        bad_json_req = urllib.request.Request(
            f"{base_url}/api/edits",
            data=b"{not-json",
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with pytest.raises(urllib.error.HTTPError) as exc_info:
            urllib.request.urlopen(bad_json_req, timeout=5)
        assert exc_info.value.code == 400
        assert json.loads(exc_info.value.read().decode("utf-8"))["ok"] is False

        # Unknown POST endpoint returns 404
        not_found_req = urllib.request.Request(f"{base_url}/api/other", data=b"{}", method="POST")
        with pytest.raises(urllib.error.HTTPError) as exc_info:
            urllib.request.urlopen(not_found_req, timeout=5)
        assert exc_info.value.code == 404
    finally:
        httpd.shutdown()
        thread.join(timeout=5.0)
