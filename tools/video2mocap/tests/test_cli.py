import json
from pathlib import Path

import pytest
from synth import stand

from video2mocap import cli


def test_cli_post_edit_metrics_and_export_bvh(tmp_path, capsys):
    m = stand(seconds=1.0)
    raw_p = tmp_path / "raw.npz"
    clean_p = tmp_path / "clean.npz"
    edited_p = tmp_path / "edited.npz"
    edits_p = tmp_path / "edits.json"
    bvh_p = tmp_path / "out.bvh"
    m.save(raw_p)
    edits_p.write_text(json.dumps([{"op": "trim", "frames": [0, 10]}]), encoding="utf-8")

    cli.main(["post", str(raw_p), "--rig", "test_humanoid", "--out", str(clean_p)])
    assert clean_p.exists()
    assert clean_p.with_suffix(".metrics.json").exists()
    out_json = json.loads(capsys.readouterr().out)
    assert "foot_skate_cm_s_mean" in out_json

    cli.main(["edit", str(clean_p), str(edits_p), "--out", str(edited_p)])
    assert edited_p.exists()
    capsys.readouterr()

    cli.main(["metrics", str(edited_p)])
    m_json = json.loads(capsys.readouterr().out)
    assert m_json["frames"] == 11
    assert "foot_skate_cm_s_mean" in m_json

    cli.main(["export", str(edited_p), "--bvh", str(bvh_p)])
    assert bvh_p.exists()


def test_cli_export_fbx_and_glb_mocked(monkeypatch, tmp_path):
    m = stand(seconds=0.5, fps=24.0)
    raw_p = tmp_path / "m.npz"
    m.save(raw_p)

    calls = []
    import video2mocap.blender as blender_mod

    def fake_fbx(src, dst, blender=None, fps=None):
        assert Path(src).exists()
        calls.append(("fbx", src, dst, blender, fps))

    def fake_glb(src, dst, blender=None, fps=None):
        assert Path(src).exists()
        calls.append(("glb", src, dst, blender, fps))

    monkeypatch.setattr(blender_mod, "bvh_to_fbx", fake_fbx)
    monkeypatch.setattr(blender_mod, "bvh_to_glb", fake_glb)

    fbx_p = tmp_path / "out.fbx"
    glb_p = tmp_path / "out.glb"
    cli.main(["export", str(raw_p), "--fbx", str(fbx_p), "--glb", str(glb_p), "--blender", "/fake/blender"])

    assert calls[0][0] == "fbx" and calls[0][2] == str(fbx_p) and calls[0][3] == "/fake/blender"
    assert calls[0][4] == pytest.approx(24.0)
    assert calls[1][0] == "glb" and calls[1][2] == str(glb_p) and calls[1][4] == pytest.approx(24.0)
    # No orphan .bvh files left in output directory or temp directory
    assert list(tmp_path.glob("*.bvh")) == []
    assert not Path(calls[0][1]).exists()

    # When --bvh is explicitly requested, it is preserved and reused
    calls.clear()
    bvh_p = tmp_path / "explicit.bvh"
    cli.main(["export", str(raw_p), "--bvh", str(bvh_p), "--fbx", str(fbx_p), "--glb", str(glb_p)])
    assert bvh_p.exists()
    assert calls[0][1] == str(bvh_p) and calls[1][1] == str(bvh_p)
    assert calls[0][4] == pytest.approx(24.0) and calls[1][4] == pytest.approx(24.0)


def test_cli_unknown_rig_exits():
    with pytest.raises(SystemExit, match="unknown rig"):
        cli._rig("nonexistent_rig")


def test_cli_dispatch_run_view_review_scan_catastro(monkeypatch, tmp_path, capsys):
    # run
    run_calls = []
    import video2mocap.run as run_mod

    monkeypatch.setattr(run_mod, "run_video", lambda *a, **kw: run_calls.append((a, kw)))
    cli.main(["run", "in.mp4", "--out", str(tmp_path / "r"), "--fast", "--moving-cam", "--fbx", "--glb"])
    assert run_calls[0][1]["extra"] == ["--no_imgfeat"]
    assert run_calls[0][1]["static_cam"] is False
    assert run_calls[0][1]["fbx"] is True and run_calls[0][1]["glb"] is True

    # view
    view_calls = []
    import video2mocap.viewer.export as viewer_mod

    monkeypatch.setattr(
        viewer_mod, "serve", lambda d, port=8765, open_browser=True: view_calls.append((d, port, open_browser))
    )
    cli.main(["view", str(tmp_path), "--port", "9000", "--no-browser"])
    assert view_calls == [(str(tmp_path), 9000, False)]

    # review
    m = stand(seconds=0.5)
    mp = tmp_path / "m.npz"
    m.save(mp)
    monkeypatch.setattr(cli, "render_contact_sheet", lambda _m, frames, out, *_a, **_kw: out)
    import video2mocap.review_io as review_io_mod

    monkeypatch.setattr(review_io_mod, "load_review_inputs", lambda _td, _fs: (None, None, None))
    cli.main(["review", str(mp), "--out", str(tmp_path / "sheet.png"), "--track-dir", str(tmp_path)])
    rev_out = json.loads(capsys.readouterr().out)
    assert rev_out["sheet"] == str(tmp_path / "sheet.png")

    # scan
    scan_calls = []
    import video2mocap.scan.pipeline as scan_mod

    monkeypatch.setattr(scan_mod, "scan", lambda src, out, cfg: scan_calls.append((src, out, cfg)) or {"ok": True})
    cli.main(["scan", str(tmp_path), "--out", str(tmp_path / "s"), "--clean", "--no-refine", "--matcher", "sequential"])
    assert scan_calls[0][2].clean is True
    assert scan_calls[0][2].refine is False
    assert scan_calls[0][2].matcher == "sequential"
    assert json.loads(capsys.readouterr().out) == {"ok": True}

    # catastro
    import video2mocap.scan.catastro as cat_mod

    monkeypatch.setattr(cat_mod, "area_polygon_utm", lambda gj, name: "POLY")
    monkeypatch.setattr(cat_mod, "parcels_in", lambda poly, delay_s=1.0: [{"rc": "R1"}])
    monkeypatch.setattr(cat_mod, "fetch_photos", lambda parcels, out, delay_s=1.0: {"R1": {"status": "ok"}})
    cat_out = tmp_path / "cat"
    cli.main(["catastro", "--geojson", "a.geojson", "--name", "el Raval", "--out", str(cat_out), "--delay", "0"])
    assert (cat_out / "parcels.json").exists()
    out_lines = capsys.readouterr().out.strip().splitlines()
    assert json.loads(out_lines[-1]) == {"ok": 1, "no_photo": 0, "error": 0}


def test_cli_face_subcommands_mocked(monkeypatch, tmp_path, capsys):
    import video2mocap.face.attach as attach_mod
    import video2mocap.face.capture as capture_mod
    import video2mocap.face.godot_export as godot_mod
    import video2mocap.face.sync as sync_mod

    class FakeTake:
        num_frames = 5

        def __init__(self):
            self.meta = {"source": "face.mp4"}

        def save(self, path):
            (tmp_path / "saved.flag").write_text(str(path))

        @classmethod
        def load(cls, _path):
            return cls()

    monkeypatch.setattr(capture_mod, "FaceTake", FakeTake)
    monkeypatch.setattr(capture_mod, "capture_face", lambda _v: FakeTake())
    monkeypatch.setattr(capture_mod, "capture_face_from_track", lambda _r, _p: FakeTake())
    monkeypatch.setattr(attach_mod, "attach_face", lambda *a, **kw: "attached.npz")
    monkeypatch.setattr(sync_mod, "sync_offset", lambda *a, **kw: {"offset_s": 0.25})
    monkeypatch.setattr(godot_mod, "export_face_to_godot_tres", lambda take, out, **kw: (out, kw))

    cli.main(["face", "capture", "f.mp4", "--out", str(tmp_path / "take.npz")])
    assert json.loads(capsys.readouterr().out)["frames"] == 5

    cli.main(["face", "from-body", str(tmp_path), "--person", "0"])
    assert "take" in json.loads(capsys.readouterr().out)

    cli.main(["face", "sync", "body.mp4", "face.mp4", "--method", "clap"])
    assert json.loads(capsys.readouterr().out) == {"offset_s": 0.25}

    cli.main(["face", "attach", str(tmp_path), "--person", "0", "--take", "t.npz", "--offset", "0.5"])
    assert "attached.npz" in capsys.readouterr().out

    cli.main(["face", "export-godot", "t.npz", "--out", "out.tres", "--head-rest-quat", "1,0,0,0"])
    assert "wrote" in capsys.readouterr().out

    with pytest.raises(SystemExit, match="4 comma-separated floats"):
        cli.main(["face", "export-godot", "t.npz", "--out", "out.tres", "--head-rest-quat", "1,0,0"])
