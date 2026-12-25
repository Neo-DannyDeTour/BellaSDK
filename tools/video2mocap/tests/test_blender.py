import subprocess
from pathlib import Path
from types import SimpleNamespace

import pytest

from video2mocap import blender


def test_find_blender_resolution_order(monkeypatch):
    # 1. Explicit argument wins
    assert blender.find_blender("/custom/blender") == "/custom/blender"

    # 2. BLENDER environment variable
    monkeypatch.setenv("BLENDER", "/env/blender")
    assert blender.find_blender() == "/env/blender"

    # 3. shutil.which fallback
    monkeypatch.delenv("BLENDER", raising=False)
    monkeypatch.setattr(blender.shutil, "which", lambda _name: "/which/blender")
    assert blender.find_blender() == "/which/blender"

    # 4. Candidate path fallback
    monkeypatch.setattr(blender.shutil, "which", lambda _name: None)
    monkeypatch.setattr(blender.glob, "glob", lambda _pat: [])
    monkeypatch.setattr(Path, "exists", lambda self: str(self) == "/usr/bin/blender")
    assert blender.find_blender() == "/usr/bin/blender"

    # 5. Missing everywhere -> FileNotFoundError
    monkeypatch.setattr(Path, "exists", lambda _self: False)
    with pytest.raises(FileNotFoundError, match="Blender not found"):
        blender.find_blender()


def test_bvh_to_fbx_command_construction_and_errors(monkeypatch, tmp_path):
    bvh_p = tmp_path / "in.bvh"
    fbx_p = tmp_path / "out.fbx"
    bvh_p.write_text("HIERARCHY\n", encoding="utf-8")

    captured = []

    def fake_run(cmd, check=False, capture_output=True, text=True):
        captured.append((cmd, check, capture_output, text))
        fbx_p.write_bytes(b"fake-fbx")
        return SimpleNamespace(returncode=0, stdout="ok", stderr="")

    monkeypatch.setattr(subprocess, "run", fake_run)

    blender.bvh_to_fbx(str(bvh_p), str(fbx_p), blender="/fake/blender", fps=29.97)
    cmd, check, capture_output, text = captured[0]
    assert check is False and capture_output is True and text is True
    assert cmd == [
        "/fake/blender",
        "--background",
        "--factory-startup",
        "--python",
        str(blender.SCRIPT),
        "--",
        str(bvh_p.resolve()),
        str(fbx_p.resolve()),
        "--fps",
        "29.97",
    ]

    # Without fps flag
    fbx_p.unlink()
    blender.bvh_to_fbx(str(bvh_p), str(fbx_p), blender="/fake/blender")
    assert "--fps" not in captured[1][0]

    # Non-zero exit code raises RuntimeError
    def fake_fail(_cmd, **_kw):
        return SimpleNamespace(returncode=1, stdout="out", stderr="boom")

    monkeypatch.setattr(subprocess, "run", fake_fail)
    with pytest.raises(RuntimeError, match="Blender export failed"):
        blender.bvh_to_fbx(str(bvh_p), str(fbx_p), blender="/fake/blender")

    # Zero exit code but missing output file raises RuntimeError
    fbx_p.unlink()
    monkeypatch.setattr(subprocess, "run", lambda _cmd, **_kw: SimpleNamespace(returncode=0, stdout="", stderr=""))
    with pytest.raises(RuntimeError, match="Blender export failed"):
        blender.bvh_to_fbx(str(bvh_p), str(fbx_p), blender="/fake/blender")


def test_bvh_to_glb_command_construction_and_errors(monkeypatch, tmp_path):
    bvh_p = tmp_path / "in.bvh"
    glb_p = tmp_path / "out.glb"
    bvh_p.write_text("HIERARCHY\n", encoding="utf-8")

    captured = []

    def fake_run(cmd, check=False, capture_output=True, text=True):
        captured.append(cmd)
        glb_p.write_bytes(b"glTF")
        return SimpleNamespace(returncode=0, stdout="ok", stderr="")

    monkeypatch.setattr(subprocess, "run", fake_run)

    blender.bvh_to_glb(str(bvh_p), str(glb_p), blender="/fake/blender", fps=30.0)
    assert captured[0] == [
        "/fake/blender",
        "--background",
        "--factory-startup",
        "--python",
        str(blender.SCRIPT_GLB),
        "--",
        str(bvh_p.resolve()),
        str(glb_p.resolve()),
        "--remap-godot",
        "--fps",
        "30.0",
    ]

    # Without fps flag
    glb_p.unlink()
    blender.bvh_to_glb(str(bvh_p), str(glb_p), blender="/fake/blender")
    assert "--fps" not in captured[1]

    # Non-zero exit code raises RuntimeError
    monkeypatch.setattr(subprocess, "run", lambda _cmd, **_kw: SimpleNamespace(returncode=2, stdout="", stderr="err"))
    with pytest.raises(RuntimeError, match="Blender GLB export failed"):
        blender.bvh_to_glb(str(bvh_p), str(glb_p), blender="/fake/blender")

    # Zero exit code but missing output file raises RuntimeError
    glb_p.unlink()
    monkeypatch.setattr(subprocess, "run", lambda _cmd, **_kw: SimpleNamespace(returncode=0, stdout="", stderr=""))
    with pytest.raises(RuntimeError, match="Blender GLB export failed"):
        blender.bvh_to_glb(str(bvh_p), str(glb_p), blender="/fake/blender")
