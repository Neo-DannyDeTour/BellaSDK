"""Unit tests for tools/scripts/setup_tts.py."""

from __future__ import annotations

import pathlib
import sys
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import setup_tts  # noqa: E402


class TestSetupTTS(unittest.TestCase):
    """Verify sherpa-onnx release archive naming in setup_tts."""

    def test_windows_archive_matches_v1_12_14_release(self) -> None:
        self.assertEqual(setup_tts.SHERPA_VERSION, "v1.12.14")
        self.assertEqual(
            setup_tts.PLATFORM_ARCHIVES["windows"],
            "sherpa-onnx-v1.12.14-win-x64-shared.tar.bz2",
        )
        self.assertEqual(
            setup_tts.PLATFORM_ARCHIVES["linux"],
            "sherpa-onnx-v1.12.14-linux-x64-shared.tar.bz2",
        )
        self.assertEqual(
            setup_tts.PLATFORM_ARCHIVES["macos"],
            "sherpa-onnx-v1.12.14-osx-universal2-shared.tar.bz2",
        )


if __name__ == "__main__":
    unittest.main()
