#!/usr/bin/env python3
"""Verify HarmonyOS color token parity and WCAG 2.2 AA contrast ratios.

Checks:
1. Key parity between resources/base/element/color.json (Light) and
   resources/dark/element/color.json (Dark).
2. Value parity between ThemeManager.ets (LightTheme / DarkTheme) and the
   canonical color.json token files (zero diverging hex values).
3. WCAG 2.2 SC 1.4.3 (4.5:1 normal text) and SC 1.4.11 (3.0:1 large text /
   non-text UI components, icons, dots, borders) across all registered pairs.
4. Absence of banned hardcoded failing hex literals in migrated ArkTS UI files.
"""

from __future__ import annotations

import json
import re
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, List, Tuple

ROOT = Path(__file__).resolve().parents[1]
LIGHT_COLOR_JSON = ROOT / "entry/src/main/resources/base/element/color.json"
DARK_COLOR_JSON = ROOT / "entry/src/main/resources/dark/element/color.json"
THEME_MANAGER_ETS = ROOT / "entry/src/main/ets/common/ThemeManager.ets"

# Canonical mapping from ThemeManager AppTheme properties to color.json token names.
THEME_MANAGER_TOKEN_MAP: Dict[str, str] = {
    "startWindowBackground": "start_window_background",
    "titlebarBackground": "titlebar_background",
    "backgroundColor": "page_background",
    "surfaceColor": "card_background",
    "cardColor": "card_background",
    "sidebarBackground": "sidebar_background",
    "surfaceElevated": "surface_elevated",
    "sidebarItemSelected": "sidebar_item_selected",
    "primaryTextColor": "text_primary",
    "secondaryTextColor": "text_secondary",
    "tertiaryTextColor": "text_tertiary",
    "accentTextColor": "accent_text",
    "accentFillColor": "accent_fill",
    "accentFillPressedColor": "accent_fill_pressed",
    "onAccentTextColor": "on_accent_text",
    "onSemanticTextColor": "on_semantic_text",
    "brandColor": "accent_fill",
    "brandColorPressed": "accent_fill_pressed",
    "brandColorDisabled": "text_tertiary",
    "actionSuccess": "action_success",
    "actionWarning": "action_warning",
    "actionDanger": "action_danger",
    "successColor": "status_running",
    "warningColor": "status_warning",
    "errorColor": "status_failed",
    "statusRunning": "status_running",
    "statusWarning": "status_warning",
    "statusFailed": "status_failed",
    "statusStopped": "status_stopped",
    "statusInfo": "status_info",
    "statusBadgeBg": "status_badge_bg",
    "statusDangerBg": "status_danger_bg",
    "statusRunningOnDark": "status_running_on_dark",
    "statusWarningOnDark": "status_warning_on_dark",
    "statusFailedOnDark": "status_failed_on_dark",
    "statusStoppedOnDark": "status_stopped_on_dark",
    "statusInfoOnDark": "status_info_on_dark",
    "consoleBackground": "console_background",
    "consoleSurface": "console_surface",
    "consoleInputBg": "console_input_bg",
    "consoleText": "console_text",
    "consolePlaceholder": "console_placeholder",
    "vncBackground": "vnc_background",
    "vncChromeBg": "vnc_chrome_bg",
    "vncWaitingText": "vnc_waiting_text",
    "modifierCtrl": "modifier_ctrl",
    "modifierAlt": "modifier_alt",
    "modifierShift": "modifier_shift",
    "modifierWin": "modifier_win",
    "modifierAi": "modifier_ai",
    "dividerColor": "divider",
    "borderColor": "border",
    "shadowColor": "shadow",
}


@dataclass(frozen=True)
class ContrastPair:
    fg: str
    bg: str
    min_ratio: float
    criterion: str
    context: str


# Registered WCAG 2.2 AA pairs audited in both Light and Dark modes.
REGISTERED_PAIRS: Tuple[ContrastPair, ...] = (
    # Neutral primary / secondary / tertiary text on operational surfaces
    ContrastPair("text_primary", "page_background", 4.5, "SC 1.4.3", "Primary text on page"),
    ContrastPair("text_primary", "card_background", 4.5, "SC 1.4.3", "Primary text on card"),
    ContrastPair("text_primary", "sidebar_background", 4.5, "SC 1.4.3", "Primary text on sidebar"),
    ContrastPair("text_primary", "titlebar_background", 4.5, "SC 1.4.3", "Primary text on titlebar"),
    ContrastPair("text_primary", "surface_elevated", 4.5, "SC 1.4.3", "Primary text on elevated surface"),
    ContrastPair("text_primary", "sidebar_item_selected", 4.5, "SC 1.4.3", "Primary text on selected row"),
    ContrastPair("text_secondary", "page_background", 4.5, "SC 1.4.3", "Secondary text on page"),
    ContrastPair("text_secondary", "card_background", 4.5, "SC 1.4.3", "Secondary text on card"),
    ContrastPair("text_secondary", "sidebar_background", 4.5, "SC 1.4.3", "Secondary text on sidebar"),
    ContrastPair("text_secondary", "titlebar_background", 4.5, "SC 1.4.3", "Secondary text on titlebar"),
    ContrastPair("text_secondary", "surface_elevated", 4.5, "SC 1.4.3", "Secondary text on elevated surface"),
    ContrastPair("text_secondary", "sidebar_item_selected", 4.5, "SC 1.4.3", "Secondary text on selected row"),
    ContrastPair("text_tertiary", "page_background", 4.5, "SC 1.4.3", "Tertiary text on page"),
    ContrastPair("text_tertiary", "card_background", 4.5, "SC 1.4.3", "Tertiary text on card"),
    ContrastPair("text_tertiary", "sidebar_background", 4.5, "SC 1.4.3", "Tertiary text on sidebar"),
    ContrastPair("text_tertiary", "titlebar_background", 4.5, "SC 1.4.3", "Tertiary text on titlebar"),
    ContrastPair("text_tertiary", "surface_elevated", 4.5, "SC 1.4.3", "Tertiary text on elevated surface"),
    ContrastPair("text_tertiary", "sidebar_item_selected", 4.5, "SC 1.4.3", "Tertiary text on selected row"),
    # Separated accent text vs selection fill (prevents 1.00:1 selected row regression)
    ContrastPair("accent_text", "page_background", 4.5, "SC 1.4.3", "Accent text on page"),
    ContrastPair("accent_text", "card_background", 4.5, "SC 1.4.3", "Accent text on card"),
    ContrastPair("accent_text", "sidebar_background", 4.5, "SC 1.4.3", "Accent text on sidebar"),
    ContrastPair("accent_text", "sidebar_item_selected", 4.5, "SC 1.4.3", "Selected row accent text & checkmark"),
    ContrastPair("accent", "sidebar_item_selected", 4.5, "SC 1.4.3", "Legacy accent alias on selected row"),
    # Primary action button fill & foreground
    ContrastPair("on_accent_text", "accent_fill", 4.5, "SC 1.4.3", "Primary button text on accent_fill"),
    ContrastPair("on_accent_text", "accent_fill_pressed", 4.5, "SC 1.4.3", "Primary button text on pressed fill"),
    ContrastPair("accent_fill", "card_background", 3.0, "SC 1.4.11", "Primary button boundary on card"),
    ContrastPair("accent_fill", "page_background", 3.0, "SC 1.4.11", "Primary button boundary on page"),
    # Component boundaries (1px Cloud Design borders)
    ContrastPair("border", "card_background", 3.0, "SC 1.4.11", "Interactive border on card"),
    ContrastPair("border", "page_background", 3.0, "SC 1.4.11", "Interactive border on page"),
    ContrastPair("border", "sidebar_background", 3.0, "SC 1.4.11", "Interactive border on sidebar"),
    ContrastPair("border", "sidebar_item_selected", 3.0, "SC 1.4.11", "Selected row border"),
    # Semantic action buttons
    ContrastPair("on_semantic_text", "action_success", 4.5, "SC 1.4.3", "Success action button label"),
    ContrastPair("on_semantic_text", "action_warning", 4.5, "SC 1.4.3", "Warning action button label"),
    ContrastPair("on_semantic_text", "action_danger", 4.5, "SC 1.4.3", "Danger action button label"),
    # Status badges & dots on adaptive surfaces
    ContrastPair("status_running", "card_background", 4.5, "SC 1.4.3", "Running status on card"),
    ContrastPair("status_running", "status_badge_bg", 4.5, "SC 1.4.3", "Running status on badge"),
    ContrastPair("status_running", "sidebar_item_selected", 4.5, "SC 1.4.3", "Running dot on selected row"),
    ContrastPair("status_warning", "card_background", 4.5, "SC 1.4.3", "Warning status on card"),
    ContrastPair("status_warning", "status_badge_bg", 4.5, "SC 1.4.3", "Warning status on badge"),
    ContrastPair("status_failed", "card_background", 4.5, "SC 1.4.3", "Failed status on card"),
    ContrastPair("status_failed", "status_badge_bg", 4.5, "SC 1.4.3", "Failed status on badge"),
    ContrastPair("status_failed", "status_danger_bg", 4.5, "SC 1.4.3", "Error banner text"),
    ContrastPair("status_stopped", "card_background", 4.5, "SC 1.4.3", "Stopped status on card"),
    ContrastPair("status_stopped", "status_badge_bg", 4.5, "SC 1.4.3", "Stopped status on badge"),
    ContrastPair("status_info", "card_background", 4.5, "SC 1.4.3", "Info status on card"),
    ContrastPair("status_info", "status_badge_bg", 4.5, "SC 1.4.3", "Info status on badge"),
    # Dark-surface status indicators (Console, VNC, dark VM cards)
    ContrastPair("status_running_on_dark", "console_surface", 4.5, "SC 1.4.3", "Running status on dark chrome"),
    ContrastPair("status_running_on_dark", "vnc_chrome_bg", 4.5, "SC 1.4.3", "Running status on VNC bar"),
    ContrastPair("status_warning_on_dark", "console_surface", 4.5, "SC 1.4.3", "Warning status on dark chrome"),
    ContrastPair("status_failed_on_dark", "console_surface", 4.5, "SC 1.4.3", "Failed status on dark chrome"),
    ContrastPair("status_failed_on_dark", "vnc_chrome_bg", 4.5, "SC 1.4.3", "Failed status on VNC bar"),
    ContrastPair("status_stopped_on_dark", "console_surface", 4.5, "SC 1.4.3", "Stopped status on dark chrome"),
    ContrastPair("status_info_on_dark", "console_surface", 4.5, "SC 1.4.3", "Info status on dark chrome"),
    # Terminal, VNC, and VirtualKeyHub dark surfaces
    ContrastPair("console_text", "console_background", 4.5, "SC 1.4.3", "Terminal output text"),
    ContrastPair("console_text", "console_input_bg", 4.5, "SC 1.4.3", "Terminal input text"),
    ContrastPair("console_placeholder", "console_input_bg", 4.5, "SC 1.4.3", "Terminal input placeholder"),
    ContrastPair("vnc_waiting_text", "vnc_background", 4.5, "SC 1.4.3", "VNC waiting text on black"),
    ContrastPair("vnc_waiting_text", "vnc_chrome_bg", 4.5, "SC 1.4.3", "VNC secondary chrome text"),
    ContrastPair("vnc_waiting_text", "console_surface", 4.5, "SC 1.4.3", "Console / VirtualKeyHub muted text"),
    ContrastPair("on_semantic_text", "console_surface", 4.5, "SC 1.4.3", "Console / VirtualKeyHub primary text"),
    ContrastPair("on_semantic_text", "vnc_chrome_bg", 4.5, "SC 1.4.3", "VNC header title"),
    # VirtualKeyHub locked modifier keys
    ContrastPair("on_semantic_text", "modifier_ctrl", 4.5, "SC 1.4.3", "Locked Ctrl modifier label"),
    ContrastPair("on_semantic_text", "modifier_alt", 4.5, "SC 1.4.3", "Locked Alt modifier label"),
    ContrastPair("on_semantic_text", "modifier_shift", 4.5, "SC 1.4.3", "Locked Shift modifier label"),
    ContrastPair("on_semantic_text", "modifier_win", 4.5, "SC 1.4.3", "Locked Win modifier label"),
    ContrastPair("on_semantic_text", "modifier_ai", 4.5, "SC 1.4.3", "Locked AI modifier label"),
)

BANNED_FAILING_HEXES: Tuple[str, ...] = (
    "#34C759",
    "#FF9500",
    "#FF3B30",
    "#45B7D1",
    "#4ECDC4",
    "#336633",
    "#666666",
    "#AAAAAA",
    "#FF6B6B",
)

MIGRATED_ARKTS_FILES: Tuple[str, ...] = (
    "entry/src/main/ets/common/ThemeManager.ets",
    "entry/src/main/ets/pages/Index.ets",
    "entry/src/main/ets/pages/ConsoleWindow.ets",
    "entry/src/main/ets/pages/VNCNativeViewer.ets",
    "entry/src/main/ets/pages/VMManagementPage.ets",
    "entry/src/main/ets/pages/DownloadPage.ets",
    "entry/src/main/ets/pages/Settings.ets",
    "entry/src/main/ets/pages/MinePage.ets",
    "entry/src/main/ets/components/VMCreateWizard.ets",
    "entry/src/main/ets/components/VMCard.ets",
    "entry/src/main/ets/components/VirtualKeyHub.ets",
    "entry/src/main/ets/components/CommandPalette.ets",
    "entry/src/main/ets/components/CustomTitleBar.ets",
    "entry/src/main/ets/components/VMListPanel.ets",
    "entry/src/main/ets/components/EmptyState.ets",
)


def parse_hex_rgb(hex_color: str) -> Tuple[int, int, int]:
    """Parse #RRGGBB (or #RGB) into (r, g, b) 0..255."""
    raw = hex_color.strip().lstrip("#")
    if len(raw) == 3:
        raw = "".join(ch * 2 for ch in raw)
    if len(raw) != 6 or not re.fullmatch(r"[0-9a-fA-F]{6}", raw):
        raise ValueError(f"Expected opaque 6-digit hex color, got: {hex_color!r}")
    return int(raw[0:2], 16), int(raw[2:4], 16), int(raw[4:6], 16)


def relative_luminance(hex_color: str) -> float:
    """Compute WCAG 2.2 relative luminance for an opaque sRGB hex color."""
    r, g, b = parse_hex_rgb(hex_color)

    def linearize(channel: int) -> float:
        srgb = channel / 255.0
        if srgb <= 0.04045:
            return srgb / 12.92
        return ((srgb + 0.055) / 1.055) ** 2.4

    return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)


def contrast_ratio(fg_hex: str, bg_hex: str) -> float:
    """Compute WCAG 2.2 contrast ratio between two opaque sRGB hex colors."""
    l1 = relative_luminance(fg_hex)
    l2 = relative_luminance(bg_hex)
    lighter = max(l1, l2)
    darker = min(l1, l2)
    return (lighter + 0.05) / (darker + 0.05)


def load_color_json(path: Path) -> Dict[str, str]:
    data = json.loads(path.read_text(encoding="utf-8"))
    colors: Dict[str, str] = {}
    for entry in data.get("color", []):
        name = entry["name"]
        value = entry["value"].upper()
        if name in colors:
            raise ValueError(f"Duplicate color token {name!r} in {path}")
        colors[name] = value
    return colors


def parse_theme_object(source: str, const_name: str) -> Dict[str, str]:
    pattern = re.compile(
        rf"export\s+const\s+{re.escape(const_name)}\s*:\s*AppTheme\s*=\s*\{{(.*?)\}}",
        re.DOTALL,
    )
    match = pattern.search(source)
    if not match:
        raise ValueError(f"Could not find `export const {const_name}: AppTheme = {{...}}`")
    body = match.group(1)
    result: Dict[str, str] = {}
    for prop, value in re.findall(r"([A-Za-z0-9_]+)\s*:\s*'(#[0-9A-Fa-f]{6,8})'", body):
        result[prop] = value.upper()
    return result


def verify_tokens(
    light_tokens: Dict[str, str],
    dark_tokens: Dict[str, str],
    light_theme: Dict[str, str],
    dark_theme: Dict[str, str],
    pairs: Iterable[ContrastPair] = REGISTERED_PAIRS,
) -> List[str]:
    errors: List[str] = []

    light_keys = set(light_tokens.keys())
    dark_keys = set(dark_tokens.keys())
    if light_keys != dark_keys:
        missing_dark = sorted(light_keys - dark_keys)
        missing_light = sorted(dark_keys - light_keys)
        if missing_dark:
            errors.append(f"dark/color.json missing keys: {missing_dark}")
        if missing_light:
            errors.append(f"base/color.json missing keys: {missing_light}")

    # Verify ThemeManager parity with color.json
    for mode_name, theme_obj, json_tokens in (
        ("LightTheme", light_theme, light_tokens),
        ("DarkTheme", dark_theme, dark_tokens),
    ):
        for prop, token_name in THEME_MANAGER_TOKEN_MAP.items():
            if prop not in theme_obj:
                errors.append(f"{mode_name} missing property '{prop}' (mapped to '{token_name}')")
                continue
            if token_name not in json_tokens:
                errors.append(f"{mode_name}.{prop} maps to missing color.json token '{token_name}'")
                continue
            if theme_obj[prop] != json_tokens[token_name]:
                errors.append(
                    f"{mode_name}.{prop} ({theme_obj[prop]}) diverges from "
                    f"color.json '{token_name}' ({json_tokens[token_name]})"
                )

    # Verify WCAG 2.2 AA contrast ratios across all registered pairs
    for mode_name, palette in (("Light", light_tokens), ("Dark", dark_tokens)):
        for pair in pairs:
            if pair.fg not in palette or pair.bg not in palette:
                errors.append(
                    f"[{mode_name}] Missing token for pair {pair.fg} on {pair.bg} ({pair.context})"
                )
                continue
            ratio = contrast_ratio(palette[pair.fg], palette[pair.bg])
            if ratio < pair.min_ratio:
                errors.append(
                    f"[{mode_name}] FAIL {pair.criterion} ({pair.context}): "
                    f"{pair.fg} ({palette[pair.fg]}) on {pair.bg} ({palette[pair.bg]}) = "
                    f"{ratio:.2f}:1 < {pair.min_ratio:.1f}:1"
                )

    return errors


def scan_banned_hexes(
    root: Path = ROOT,
    files: Iterable[str] = MIGRATED_ARKTS_FILES,
    banned: Iterable[str] = BANNED_FAILING_HEXES,
) -> List[str]:
    errors: List[str] = []
    banned_regex = re.compile(
        r"(" + "|".join(re.escape(h) for h in banned) + r")\b",
        re.IGNORECASE,
    )
    for rel_path in files:
        path = root / rel_path
        if not path.exists():
            errors.append(f"Expected migrated file missing: {rel_path}")
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
            for match in banned_regex.finditer(line):
                errors.append(
                    f"Banned hardcoded hex {match.group(1)} found in {rel_path}:{lineno}"
                )
    return errors


def main() -> int:
    start = time.perf_counter()
    light_tokens = load_color_json(LIGHT_COLOR_JSON)
    dark_tokens = load_color_json(DARK_COLOR_JSON)
    theme_src = THEME_MANAGER_ETS.read_text(encoding="utf-8")
    light_theme = parse_theme_object(theme_src, "LightTheme")
    dark_theme = parse_theme_object(theme_src, "DarkTheme")

    errors = verify_tokens(light_tokens, dark_tokens, light_theme, dark_theme)
    errors.extend(scan_banned_hexes())

    elapsed = time.perf_counter() - start
    if errors:
        print(f"FAIL theme contrast verification ({len(errors)} error(s) in {elapsed:.3f}s):")
        for err in errors:
            print(f"  - {err}")
        return 1

    print(
        f"PASS theme contrast verification: {len(light_tokens)} canonical tokens, "
        f"{len(THEME_MANAGER_TOKEN_MAP)} ThemeManager mappings, "
        f"{len(REGISTERED_PAIRS) * 2} WCAG 2.2 AA pairs, "
        f"{len(MIGRATED_ARKTS_FILES)} migrated ArkTS files checked in {elapsed:.3f}s"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
