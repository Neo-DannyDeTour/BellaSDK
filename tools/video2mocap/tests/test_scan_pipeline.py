import json
from types import SimpleNamespace

import numpy as np
import pytest
from PIL import Image

from video2mocap.scan import clean as scan_clean
from video2mocap.scan import pipeline


def test_tool_resolves_env_and_raises_when_missing(monkeypatch, tmp_path):
    fake_colmap = tmp_path / "colmap"
    fake_colmap.write_text("#!/bin/sh\n")
    monkeypatch.setenv("COLMAP", str(fake_colmap))
    assert pipeline.tool("colmap") == str(fake_colmap)

    mvs_dir = tmp_path / "openmvs"
    mvs_dir.mkdir()
    fake_densify = mvs_dir / "DensifyPointCloud"
    fake_densify.write_text("#!/bin/sh\n")
    monkeypatch.setenv("OPENMVS_DIR", str(mvs_dir))
    assert pipeline.tool("DensifyPointCloud") == str(fake_densify)

    monkeypatch.delenv("COLMAP", raising=False)
    monkeypatch.delenv("OPENMVS_DIR", raising=False)
    monkeypatch.setattr(pipeline.shutil, "which", lambda _n: None)
    monkeypatch.setattr(pipeline.Path, "home", classmethod(lambda cls: tmp_path / "nohome"))
    with pytest.raises(FileNotFoundError, match="colmap not found"):
        pipeline.tool("colmap")


def test_run_logs_command_and_raises_on_nonzero(monkeypatch, tmp_path):
    log = tmp_path / "scan.log"
    monkeypatch.setattr(pipeline.subprocess, "run", lambda *a, **kw: SimpleNamespace(returncode=0))
    pipeline.run(["echo", "hello"], log)
    text = log.read_text(encoding="utf-8")
    assert "$ echo hello" in text
    assert "[exit 0" in text

    monkeypatch.setattr(pipeline.subprocess, "run", lambda *a, **kw: SimpleNamespace(returncode=2))
    with pytest.raises(RuntimeError, match="echo failed"):
        pipeline.run(["echo", "bad"], log)


def test_sharpness_distinguishes_blurry_and_sharp():
    flat = np.full((64, 64), 128, dtype=np.uint8)
    checker = np.indices((64, 64)).sum(axis=0) % 2 * 255
    assert pipeline.sharpness(checker.astype(np.uint8)) > pipeline.sharpness(flat)


def test_ingest_directory_drops_blurry_subsamples_and_rejects_bad_input(tmp_path):
    src = tmp_path / "photos"
    src.mkdir()
    rng = np.random.default_rng(0)
    # 4 sharp textured images + 1 completely flat/blurry image
    for i in range(4):
        arr = rng.integers(0, 256, size=(200, 300, 3), dtype=np.uint8)
        Image.fromarray(arr, mode="RGB").save(src / f"img_{i}.png")
    Image.fromarray(np.full((200, 300, 3), 128, dtype=np.uint8), mode="RGB").save(src / "img_blur.png")

    out = tmp_path / "ingested"
    res = pipeline.ingest(src, out, max_images=2, max_side=100)
    assert res["dropped_blurry"] == 1
    assert res["images"] == 2
    saved = list(out.glob("*.jpg"))
    assert len(saved) == 2
    with Image.open(saved[0]) as im:
        assert max(im.size) <= 100

    bad = tmp_path / "note.txt"
    bad.write_text("not a video")
    with pytest.raises(ValueError, match="expected a folder of photos or a video"):
        pipeline.ingest(bad, tmp_path / "bad_out")


def test_sfm_stats_and_mesh_stats(monkeypatch, tmp_path):
    stdout = (
        "Registered images: 12\n"
        "Points: 3456\n"
        "Mean reprojection error: 0.42px\n"
        "Mean track length: 4.5\n"
    )
    monkeypatch.setattr(
        pipeline.subprocess,
        "run",
        lambda *a, **kw: SimpleNamespace(stdout=stdout, stderr=""),
    )
    log = tmp_path / "scan.log"
    stats = pipeline._sfm_stats("colmap", tmp_path / "sparse", log)
    assert stats == {
        "Registered images": "12",
        "Points": "3456",
        "Mean reprojection error": "0.42px",
        "Mean track length": "4.5",
    }

    obj = tmp_path / "scene_textured.obj"
    obj.write_text("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n", encoding="utf-8")
    (tmp_path / "tex.png").write_bytes(b"png")
    mstats = pipeline._mesh_stats(obj)
    assert mstats == {"vertices": 3, "triangles": 1, "textures": ["tex.png"]}


def test_scan_end_to_end_mocked_with_clean_and_manhattan_fallback(monkeypatch, tmp_path):
    src = tmp_path / "photos"
    src.mkdir()
    rng = np.random.default_rng(1)
    for i in range(2):
        arr = rng.integers(0, 256, size=(64, 64, 3), dtype=np.uint8)
        Image.fromarray(arr, mode="RGB").save(src / f"p{i}.png")

    def fake_clean_folder(images_dir, out_dir):
        (out_dir / "images_clean").mkdir(exist_ok=True)
        (out_dir / "masks").mkdir(exist_ok=True)
        report = {}
        for p in sorted(images_dir.glob("*.jpg")):
            Image.fromarray(np.zeros((16, 16), dtype=np.uint8)).save(out_dir / "masks" / f"{p.stem}.png")
            (out_dir / "images_clean" / p.name).write_bytes(p.read_bytes())
            report[p.name] = {"edited_area": 0.1}
        return report

    monkeypatch.setattr(scan_clean, "clean_folder", fake_clean_folder)
    monkeypatch.setattr(pipeline, "tool", lambda name: f"/fake/{name}")
    monkeypatch.setattr(pipeline, "_sfm_stats", lambda *_a: {"Registered images": "2"})

    commands = []

    def fake_run(cmd, log, cwd=None):
        s_cmd = [str(c) for c in cmd]
        commands.append(s_cmd)
        if "MANHATTAN-WORLD" in s_cmd:
            raise RuntimeError("no manhattan lines")
        if "TextureMesh" in s_cmd[0]:
            out_obj = cmd[cmd.index("-o") + 1]
            out_obj.write_text("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n", encoding="utf-8")
            (out_obj.parent / "scene_textured.png").write_bytes(b"png")

    monkeypatch.setattr(pipeline, "run", fake_run)

    out = tmp_path / "scan_out"
    cfg = pipeline.ScanConfig(refine=False, clean=True, matcher="sequential")
    rep = pipeline.scan(src, out, cfg=cfg)

    assert rep["stages"]["ingest"]["images"] == 2
    assert rep["stages"]["clean"] == {"edited": 2}
    assert rep["stages"]["mesh"]["triangles"] == 1
    assert (out / "report.json").exists()
    assert json.loads((out / "report.json").read_text())["stages"]["sfm"] == {"Registered images": "2"}
    # Inverted COLMAP mask written and MANHATTAN-WORLD fell back to IMAGE-ORIENTATION
    assert list((out / "colmap_masks").glob("*.jpg.png"))
    assert any("IMAGE-ORIENTATION" in c for c in commands)
    assert any("sequential_matcher" in c for c in commands)
    assert not any("RefineMesh" in c[0] for c in commands)
