"""Offline layout, input validation and edit/restore tests. No OBS session required."""

from pathlib import Path
import sys
from types import SimpleNamespace as Obj
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "prototypes"))
import pinned_desktop as pd


class GeometryTest(unittest.TestCase):
    def test_wide_canvas_and_negative_origin(self):
        left = (-1600, -80, 1600, 1200)
        self.assertEqual(
            pd.layout([(left, (-1600, -80, 800, 600), 3), (left, (-800, 520, 800, 600), 0)], (1920, 1080)),
            [(240, 0, 720, 540, 3), (960, 540, 720, 540, 0)],
        )

    def test_reject_ambiguous_or_spanning(self):
        a, b = (0, 0, 100, 100), (100, 0, 100, 100)
        for entries in [[(a, a, 1), (b, b, 2)], [(a, a, 1), (a, a, 1)], [(a, (50, 50, 100, 100), 1)]]:
            with self.assertRaises(ValueError):
                pd.layout(entries, (800, 600))

    def test_escaped_windows_keys(self):
        self.assertEqual(pd.win_key("Time#3A 1#22:Main:Timer.exe"), ("Time: 1#", "Main", "Timer.exe"))
        with self.assertRaises(ValueError):
            pd.win_key("invalid")

    def test_geometry_on_x11(self):
        def command(*args):
            if args[0] == "xrandr":
                return " 0: +*test 1280/100x800/100+0+0 test\n 1: +aux 1600/110x900/80+1280+0 aux"
            if args[0] == "xprop":
                return "_NET_CLIENT_LIST_STACKING(WINDOW): window id # 0x222, 0x100"
            return "Absolute upper-left X: 1350\n Absolute upper-left Y: 40\n Width: 320\n Height: 80\n Map State: IsViewable\n"

        with patch.dict(pd.os.environ, {"XDG_SESSION_TYPE": "x11", "WAYLAND_DISPLAY": ""}), patch.object(
            pd, "x_command", command
        ):
            self.assertEqual(
                pd.x11_geometry(["256\r\nname\r\nclass"]), [((1280, 0, 1600, 900), (1350, 40, 320, 80), 1)]
            )
            with self.assertRaises(ValueError):
                pd.x11_geometry(["999"])
            with self.assertRaises(ValueError):
                pd.x11_geometry(["0;exit"])

    def test_portal_grid(self):
        self.assertEqual(
            pd.grid(3, (1600, 900)), [(0, 0, 800, 450, 0), (800, 0, 800, 450, 1), (0, 450, 800, 450, 2)]
        )
        self.assertEqual(pd.grid(1, (1600, 900)), [(0, 0, 1600, 900, 0)])


def transform():
    return Obj(pos=Obj(x=30, y=40), scale=Obj(), bounds=Obj())


class SceneTest(unittest.TestCase):
    def setUp(self):
        pd._backup.clear()
        self.items = [
            Obj(uuid=str(i), index=i, source=pd.X11, locked=False, transform=transform()) for i in range(2)
        ]
        self.mock = Obj(
            obs_frontend_streaming_active=lambda: False,
            obs_frontend_recording_active=lambda: False,
            obs_frontend_get_current_scene=lambda: Obj(uuid="Scene"),
            obs_source_get_uuid=lambda s: s.uuid,
            obs_scene_from_source=lambda s: s,
            obs_scene_enum_items=lambda s: self.items,
            obs_sceneitem_get_source=lambda i: i,
            obs_source_get_unversioned_id=lambda s: s.source,
            obs_source_get_width=lambda _: 300,
            obs_source_get_height=lambda _: 300,
            obs_sceneitem_get_id=lambda i: int(i.uuid),
            obs_sceneitem_visible=lambda i: True,
            obs_sceneitem_get_crop=lambda *_: None,
            obs_sceneitem_crop=lambda: Obj(left=0, right=0, top=0, bottom=0),
            obs_sceneitem_locked=lambda i: i.locked,
            obs_sceneitem_get_order_position=lambda i: i.index,
            obs_sceneitem_set_order_position=lambda i, n: setattr(i, "index", n),
            obs_sceneitem_set_locked=lambda i, v: setattr(i, "locked", v),
            obs_transform_info=transform,
            obs_sceneitem_get_info2=lambda item, tr: vars(tr).update(vars(item.transform)),
            obs_sceneitem_set_info2=lambda item, tr: setattr(item, "transform", tr),
            obs_video_info=lambda: Obj(base_width=1600, base_height=900),
            obs_get_video_info=lambda _: True,
            sceneitem_list_release=lambda _: None,
            obs_source_release=lambda _: None,
            OBS_BOUNDS_SCALE_INNER=2,
            LOG_INFO=0,
            script_log=lambda *_: None,
        )
        self.patch = patch.object(pd, "obs", self.mock)
        self.patch.start()
        self.addCleanup(self.patch.stop)

    def test_restore(self):
        pd.update_layout("Scene", "grid")
        self.assertEqual([i.transform.pos.x for i in self.items], [0, 800])
        self.assertTrue(all(i.locked for i in self.items))
        pd.update_layout("Scene", "restore")
        self.assertEqual([i.transform.pos.x for i in self.items], [30, 30])
        self.assertFalse(any(i.locked for i in self.items))

    def test_refuse_scene_change_or_unsupported_item(self):
        with self.assertRaises(ValueError):
            pd.update_layout("Wrong scene", "grid")
        self.items[1].source = "color_source"
        with self.assertRaises(ValueError):
            pd.update_layout("Scene", "grid")
        self.assertFalse(any(i.locked for i in self.items))

    def test_refuse_live_changes(self):
        self.mock.obs_frontend_recording_active = lambda: True
        with self.assertRaises(ValueError):
            pd.update_layout("Scene", "grid")
        self.assertFalse(pd._backup)


if __name__ == "__main__":
    unittest.main()
