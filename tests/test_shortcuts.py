"""Unit tests for the bridge's shortcut-hint parsing and schema plumbing.

Run with: python3 -m unittest discover -s tests
"""

import importlib.util
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path

BRIDGE = Path(__file__).resolve().parents[1] / "bin" / "omarchy-global-menu-bridge"

_loader = SourceFileLoader("global_menu_bridge", str(BRIDGE))
_spec = importlib.util.spec_from_loader(_loader.name, _loader)
bridge = importlib.util.module_from_spec(_spec)
_loader.exec_module(bridge)


class SplitLabelAccelTests(unittest.TestCase):
    def test_plain_label(self):
        self.assertEqual(bridge.split_label_accel("Open"), ("Open", ""))

    def test_mnemonics_are_still_cleaned(self):
        self.assertEqual(bridge.split_label_accel("_File"), ("File", ""))
        self.assertEqual(bridge.split_label_accel("Save __As"), ("Save _As", ""))

    def test_tab_accel(self):
        self.assertEqual(bridge.split_label_accel("Open\tCtrl+O"), ("Open", "Ctrl+O"))

    def test_tab_accel_normalized(self):
        self.assertEqual(bridge.split_label_accel("Open\t<Primary>o"), ("Open", "Ctrl+O"))

    def test_tab_accel_with_mnemonic(self):
        self.assertEqual(
            bridge.split_label_accel("Save _As...\t<Control><Shift>s"),
            ("Save As...", "Ctrl+Shift+S"),
        )

    def test_empty_and_separator(self):
        self.assertEqual(bridge.split_label_accel(""), ("", ""))
        self.assertEqual(bridge.split_label_accel("|\t"), ("|", ""))

    def test_clean_menu_label_unchanged(self):
        self.assertEqual(bridge.clean_menu_label("Open\tCtrl+O"), "Open")
        self.assertEqual(bridge.clean_menu_label("Save __As"), "Save _As")


class NormalizeShortcutTests(unittest.TestCase):
    def test_gtk_accels(self):
        cases = {
            "<Control>o": "Ctrl+O",
            "<Primary><Shift>s": "Ctrl+Shift+S",
            "<Alt>F4": "Alt+F4",
            "<Control><Alt><Shift>x": "Ctrl+Alt+Shift+X",
            "<Primary>plus": "Ctrl+Plus",
            "Return": "Enter",
            "space": "Space",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(bridge.normalize_shortcut(raw), expected)

    def test_dbusmenu_arrays(self):
        cases = {
            ("<Control>o",): "Ctrl+O",
            ("Ctrl", "+", "O"): "Ctrl+O",
            ("<Control>", "o"): "Ctrl+O",
            ("<Alt>", "F4"): "Alt+F4",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(bridge.normalize_shortcut(list(raw)), expected)

    def test_multi_key_hints_are_preserved(self):
        cases = {
            "<Control>Page Down": "<Control>Page Down",
            "Ctrl+Page Down": "Ctrl+Page Down",
            "Ctrl+K, Ctrl+C": "Ctrl+K, Ctrl+C",
            "Page Up": "Page Up",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(bridge.normalize_shortcut(raw), expected)

    def test_unusable_input(self):
        for raw in (None, "", 42, [], ["", ""]):
            with self.subTest(raw=raw):
                self.assertEqual(bridge.normalize_shortcut(raw), "")


class SnapshotSchemaTests(unittest.TestCase):
    def test_every_fallback_item_has_shortcut_field(self):
        builder = bridge.SnapshotBuilder({
            "initialClass": "org.gnome.Test",
            "title": "Test",
            "address": "0x1",
            "pid": 1,
        })
        menubar = [
            builder.app_menu(),
            builder.file_menu(),
            builder.edit_menu(),
            builder.view_menu(),
            builder.window_menu(),
            builder.help_menu(),
        ]
        bridge.ensure_app_separator(menubar, builder)
        bridge.ensure_shortcut_fields(menubar)

        def walk(items):
            for item in items:
                self.assertIn("shortcut", item)
                walk(item.get("items", []))

        walk(menubar)


class NormalizeMenusTests(unittest.TestCase):
    def test_shortcut_survives_separator_collapse(self):
        item = {"id": "a", "label": "Open", "type": "item", "shortcut": "Ctrl+O"}
        menubar = [{
            "id": "file",
            "label": "File",
            "type": "menu",
            "shortcut": "",
            "items": [
                {"id": "s1", "label": "", "type": "separator", "shortcut": ""},
                {"id": "s2", "label": "", "type": "separator", "shortcut": ""},
                item,
            ],
        }]
        bridge.normalize_menus(menubar)
        self.assertEqual([i["type"] for i in menubar[0]["items"]], ["separator", "item"])
        self.assertEqual(menubar[0]["items"][1]["shortcut"], "Ctrl+O")

    def test_shortcut_is_part_of_signature(self):
        base = {"menubar": [{"id": "f", "label": "File", "type": "menu", "items": [
            {"id": "a", "label": "Open", "type": "item", "shortcut": "Ctrl+O"}
        ]}]}
        changed = {"menubar": [{"id": "f", "label": "File", "type": "menu", "items": [
            {"id": "a", "label": "Open", "type": "item", "shortcut": "Ctrl+Shift+O"}
        ]}]}
        self.assertNotEqual(
            bridge.snapshot_signature(base),
            bridge.snapshot_signature(changed),
        )


class MenuListRenderingTests(unittest.TestCase):
    def test_hints_get_measure_slack_and_do_not_elide(self):
        source = (Path(__file__).resolve().parents[1] / "MenuList.qml").read_text()
        self.assertIn("maxShortcut + root.measureSafety", source)
        start = source.index("visible: row.hasShortcut")
        end = source.index("visible: row.isSubmenu", start)
        hint_block = source[start:end]
        self.assertNotIn("elide:", hint_block)


if __name__ == "__main__":
    unittest.main()
