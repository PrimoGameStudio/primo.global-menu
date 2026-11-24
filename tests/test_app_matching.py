"""Unit tests for the app-class matching that selects a fallback menu.

Run with: python3 -m unittest discover -s tests
"""

import importlib.util
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path
from unittest.mock import patch

BRIDGE = Path(__file__).resolve().parents[1] / "bin" / "omarchy-global-menu-bridge"

_loader = SourceFileLoader("global_menu_matching_bridge", str(BRIDGE))
_spec = importlib.util.spec_from_loader(_loader.name, _loader)
bridge = importlib.util.module_from_spec(_spec)
_loader.exec_module(bridge)


class CuratedFallbackMatchingTests(unittest.TestCase):
    PID = 424242

    def setUp(self):
        # Keep the snapshot build offline: with all real extraction paths
        # negatively cached, _build() goes straight to a fallback menu.
        for source in ("org.gtk.Menus", "dbusmenu", "at-spi"):
            bridge.mark_negative_cache(self.PID, source)
        self.harvest_patch = patch.object(bridge, "harvest_enabled", return_value=False)
        self.harvest_patch.start()
        self.addCleanup(self.harvest_patch.stop)

    def snapshot(self, app_class):
        return bridge.SnapshotBuilder({
            "class": app_class,
            "initialClass": app_class,
            "title": app_class,
            "address": "0x1",
            "pid": self.PID,
        }).build()

    def test_lm_studio_does_not_get_obs_menu(self):
        snap = self.snapshot("ai.elementlabs.lmstudio")
        self.assertEqual(snap["source"], "desktop-fallback")
        labels = [item["label"] for item in snap["menubar"]]
        self.assertIn("Window", labels)
        self.assertNotIn("Docks", labels)
        self.assertNotIn("Scene Collection", labels)

    def test_other_studio_apps_do_not_get_obs_menu(self):
        snap = self.snapshot("com.google.AndroidStudio")
        self.assertEqual(snap["source"], "desktop-fallback")

    def test_obs_no_longer_gets_curated_menu(self):
        for app_class in ("com.obsproject.Studio", "OBS", "OBS Studio"):
            with self.subTest(app_class=app_class):
                snap = self.snapshot(app_class)
                self.assertEqual(snap["source"], "desktop-fallback")
                labels = [item["label"] for item in snap["menubar"]]
                self.assertNotIn("Docks", labels)
                self.assertNotIn("Scene Collection", labels)
                self.assertIn("Window", labels)

    def test_obsidian_still_gets_generic_menu(self):
        for app_class in ("Obsidian", "md.obsidian.Obsidian", "obsidian"):
            with self.subTest(app_class=app_class):
                snap = self.snapshot(app_class)
                self.assertEqual(snap["source"], "desktop-fallback")


class RegistrarOptInTests(unittest.TestCase):
    """The registrar must only be claimed when the user opted in."""

    def setUp(self):
        self.config = {"serveAppMenuRegistrar": False}
        self.config_patch = patch.object(
            bridge, "load_menu_config", return_value=self.config
        )
        self.config_patch.start()
        self.addCleanup(self.config_patch.stop)
        self.start_patch = patch.object(
            bridge.AppMenuRegistrar, "start", return_value=True
        )
        self.start_mock = self.start_patch.start()
        self.addCleanup(self.start_patch.stop)

    def test_default_does_not_start_registrar(self):
        self.assertIsNone(bridge.start_registrar_if_enabled())
        self.start_mock.assert_not_called()

    def test_opt_in_starts_registrar(self):
        self.config["serveAppMenuRegistrar"] = True
        registrar = bridge.start_registrar_if_enabled()
        self.assertIsInstance(registrar, bridge.AppMenuRegistrar)
        self.start_mock.assert_called_once_with()


if __name__ == "__main__":
    unittest.main()
