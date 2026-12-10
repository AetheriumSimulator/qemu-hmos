"""Unit tests for tools/verify_theme_contrast.py."""

import tempfile
import unittest
from pathlib import Path

import verify_theme_contrast as vtc


class ThemeContrastVerificationTests(unittest.TestCase):
    def test_wcag_contrast_math(self):
        self.assertAlmostEqual(vtc.contrast_ratio("#000000", "#FFFFFF"), 21.0, places=2)
        self.assertAlmostEqual(vtc.contrast_ratio("#007AFF", "#007AFF"), 1.0, places=2)
        self.assertAlmostEqual(vtc.contrast_ratio("#111113", "#FFFFFF"), 18.82, delta=0.1)

    def test_detects_diverging_theme_manager_token(self):
        light = vtc.load_color_json(vtc.LIGHT_COLOR_JSON)
        dark = vtc.load_color_json(vtc.DARK_COLOR_JSON)
        src = vtc.THEME_MANAGER_ETS.read_text(encoding="utf-8")
        lt = vtc.parse_theme_object(src, "LightTheme")
        dt = vtc.parse_theme_object(src, "DarkTheme")
        lt["secondaryTextColor"] = "#8E8E93"
        errors = vtc.verify_tokens(light, dark, lt, dt)
        self.assertTrue(any("secondaryTextColor" in e and "diverges" in e for e in errors), errors)

    def test_detects_failing_wcag_pair(self):
        light = vtc.load_color_json(vtc.LIGHT_COLOR_JSON)
        dark = vtc.load_color_json(vtc.DARK_COLOR_JSON)
        src = vtc.THEME_MANAGER_ETS.read_text(encoding="utf-8")
        lt = vtc.parse_theme_object(src, "LightTheme")
        dt = vtc.parse_theme_object(src, "DarkTheme")
        # Simulate the old 1.00:1 selected row bug
        light["sidebar_item_selected"] = light["accent_text"]
        lt["sidebarItemSelected"] = light["accent_text"]
        errors = vtc.verify_tokens(light, dark, lt, dt)
        self.assertTrue(
            any("Selected row accent text" in e and "1.00:1" in e for e in errors),
            errors,
        )

    def test_detects_banned_hardcoded_hex(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            sample = tmp_path / "Sample.ets"
            sample.write_text("Button('Start').backgroundColor('#34C759')\n", encoding="utf-8")
            errors = vtc.scan_banned_hexes(root=tmp_path, files=("Sample.ets",))
            self.assertEqual(len(errors), 1)
            self.assertIn("#34C759", errors[0])

    def test_repository_tokens_and_files_pass(self):
        self.assertEqual(vtc.main(), 0)


if __name__ == "__main__":
    unittest.main()
