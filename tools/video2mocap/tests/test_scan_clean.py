import json
import os
import signal
import subprocess
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

from video2mocap.scan import clean


def _save_rgb(path: Path, arr: np.ndarray) -> None:
    Image.fromarray(arr.astype(np.uint8), mode="RGB").save(path)


def test_codex_edit_missing_executable_raises(monkeypatch, tmp_path):
    monkeypatch.setattr(clean.shutil, "which", lambda _name: None)
    with pytest.raises(FileNotFoundError, match="codex CLI not found"):
        clean.codex_edit(tmp_path / "in.png", tmp_path / "out.png")


def test_codex_edit_posix_timeout_uses_killpg_without_taskkill(monkeypatch, tmp_path):
    monkeypatch.setattr(clean.shutil, "which", lambda name: "/usr/bin/codex" if name == "codex" else None)
    monkeypatch.setattr(clean.os, "name", "posix")

    popen_kwargs_seen = {}
    killpg_calls = []
    run_calls = []

    class FakeProc:
        pid = 42424

        def __init__(self):
            self.calls = 0

        def communicate(self, input=None, timeout=None):
            self.calls += 1
            if self.calls == 1:
                raise subprocess.TimeoutExpired(cmd=["codex"], timeout=timeout)
            return ("", None)

        def kill(self):
            pass

    def fake_popen(cmd, **kwargs):
        popen_kwargs_seen.update(kwargs)
        return FakeProc()

    monkeypatch.setattr(clean.subprocess, "Popen", fake_popen)
    monkeypatch.setattr(clean.subprocess, "run", lambda *a, **kw: run_calls.append((a, kw)))
    monkeypatch.setattr(clean.os, "killpg", lambda pid, sig: killpg_calls.append((pid, sig)))

    out = tmp_path / "edited.png"
    reply = clean.codex_edit(tmp_path / "in.png", out, timeout_s=5)

    assert reply == ""
    assert popen_kwargs_seen.get("start_new_session") is True
    assert killpg_calls == [(42424, signal.SIGKILL)]
    assert run_calls == []


def test_codex_edit_windows_timeout_calls_taskkill(monkeypatch, tmp_path):
    monkeypatch.setattr(clean.shutil, "which", lambda name: "C:/codex.cmd" if name == "codex" else None)
    monkeypatch.setattr(clean.os, "name", "nt")

    popen_kwargs_seen = {}
    run_calls = []

    class FakeProc:
        pid = 9876

        def __init__(self):
            self.calls = 0

        def communicate(self, input=None, timeout=None):
            self.calls += 1
            if self.calls == 1:
                raise subprocess.TimeoutExpired(cmd=["codex"], timeout=timeout)
            return ("", None)

    def fake_popen(cmd, **kwargs):
        popen_kwargs_seen.update(kwargs)
        return FakeProc()

    monkeypatch.setattr(clean.subprocess, "Popen", fake_popen)
    monkeypatch.setattr(clean.subprocess, "run", lambda cmd, **kw: run_calls.append(cmd))

    clean.codex_edit(tmp_path / "in.png", tmp_path / "edited.png", timeout_s=5)

    assert "start_new_session" not in popen_kwargs_seen
    assert run_calls == [["taskkill", "/PID", "9876", "/T", "/F"]]


def test_codex_edit_picks_newest_png_and_reads_last_message(monkeypatch, tmp_path):
    monkeypatch.setattr(clean.shutil, "which", lambda name: "/usr/bin/codex" if name == "codex" else None)

    out = tmp_path / "expected.png"
    last = out.with_suffix(".codex.txt")

    class FakeProc:
        pid = 111

        def communicate(self, input=None, timeout=None):
            # Codex wrote a different filename and the last-message file
            alt = tmp_path / "codex_chosen.png"
            _save_rgb(alt, np.full((8, 8, 3), 120, dtype=np.uint8))
            os.utime(alt, None)
            last.write_text("DONE expected.png\n", encoding="utf-8")
            return ("", None)

    monkeypatch.setattr(clean.subprocess, "Popen", lambda *a, **kw: FakeProc())

    reply = clean.codex_edit(tmp_path / "in.png", out)
    assert reply == "DONE expected.png"
    assert out.exists()


def test_composite_identical_images_produces_finite_output(monkeypatch, tmp_path):
    monkeypatch.setattr(clean, "_align", lambda orig, ed: ed)
    img = np.full((32, 32, 3), [100, 150, 200], dtype=np.uint8)
    orig_p, ed_p = tmp_path / "orig.png", tmp_path / "ed.png"
    out_p, mask_p = tmp_path / "out.jpg", tmp_path / "mask.png"
    _save_rgb(orig_p, img)
    _save_rgb(ed_p, img)

    info = clean.composite(orig_p, ed_p, out_p, mask_p)

    assert info["edited_area"] == 0.0
    assert info["editor_resized"] is False
    assert info["suspicious"] is True
    out_arr = np.asarray(Image.open(out_p))
    assert np.all(np.isfinite(out_arr))
    # JPEG compression is nearly identical to the flat colour
    assert np.abs(out_arr.astype(float) - img.astype(float)).max() <= 2.0
    assert np.asarray(Image.open(mask_p)).max() == 0


def test_composite_partial_edit_and_resize(monkeypatch, tmp_path):
    monkeypatch.setattr(clean, "_align", lambda orig, ed: ed)
    orig = np.full((64, 64, 3), [80, 90, 100], dtype=np.uint8)
    edited = orig.copy()
    edited[20:44, 20:44] = [240, 20, 20]

    orig_p, ed_p = tmp_path / "orig.png", tmp_path / "ed.png"
    out_p, mask_p = tmp_path / "out.png", tmp_path / "mask.png"
    _save_rgb(orig_p, orig)
    # Save edited at a different size to exercise resize branch
    Image.fromarray(edited, mode="RGB").resize((32, 32)).save(ed_p)

    info = clean.composite(orig_p, ed_p, out_p, mask_p)

    assert info["editor_resized"] is True
    assert 0.0 < info["edited_area"] < 1.0
    out_arr = np.asarray(Image.open(out_p))
    # Far corner is bit-identical to original
    assert np.array_equal(out_arr[0, 0], orig[0, 0])
    assert np.asarray(Image.open(mask_p)).max() == 255


def test_clean_folder_runs_and_skips_existing(monkeypatch, tmp_path):
    monkeypatch.setattr(clean, "_align", lambda orig, ed: ed)
    src = tmp_path / "src"
    out = tmp_path / "out"
    src.mkdir()
    _save_rgb(src / "a.png", np.full((32, 32, 3), 50, dtype=np.uint8))
    _save_rgb(src / "b.png", np.full((32, 32, 3), 60, dtype=np.uint8))
    (src / "ignore.txt").write_text("x")

    calls = []

    def fake_codex(image, edited_out):
        calls.append(image.name)
        if image.name == "a.png":
            _save_rgb(edited_out, np.full((32, 32, 3), 50, dtype=np.uint8))
            return "DONE"
        return "NOTHING_TO_REMOVE"

    monkeypatch.setattr(clean, "codex_edit", fake_codex)

    report = clean.clean_folder(src, out, only=["a.png", "b.png"])
    assert calls == ["a.png", "b.png"]
    assert set(report.keys()) == {"a.png", "b.png"}
    assert (out / "images_clean" / "a.jpg").exists()
    assert (out / "images_clean" / "b.jpg").exists()
    assert json.loads((out / "clean_report.json").read_text()) == report

    # Second run skips already-cleaned files
    calls.clear()
    report2 = clean.clean_folder(src, out)
    assert calls == []
    assert report2 == {}
