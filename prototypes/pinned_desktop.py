"""Experimental OBS 33 layout helper. Only touches existing scene items on request."""

import ctypes as ct
import math
import os
import re
import subprocess
import sys

try:
    import obspython as obs
except ImportError:
    obs = None  # Pure geometry and native probes can also run outside OBS.


WINDOWS = "window_capture"
X11 = "xcomposite_input"
PORTAL = {"pipewire-screen-capture-source", "pipewire-window-capture-source"}
_pending = None
_backup = {}
_delay = 5


def require(condition, message):
    if not condition:
        raise ValueError(message)


def contained(inner, outer):
    x, y, w, h = inner
    a, b, width, height = outer
    return w > 0 and h > 0 and a <= x and b <= y and x + w <= a + width and y + h <= b + height


def layout(windows, canvas):
    """Map (monitor, window rectangle, z) triples into a centered, aspect-fit OBS canvas."""
    require(windows and min(canvas) > 0, "No canvas or windows.")
    monitor = windows[0][0]
    left, top, w, h = monitor
    require(min(w, h) > 0, "Invalid monitor size.")
    scale = min(canvas[0] / w, canvas[1] / h)
    dx, dy = (canvas[0] - scale * w) / 2, (canvas[1] - scale * h) / 2
    result = []
    for screen, rect, z in windows:
        require(
            screen == monitor and contained(rect, monitor),
            "Keep the selected windows entirely on one monitor.",
        )
        x, y, width, height = rect
        result.append((dx + (x - left) * scale, dy + (y - top) * scale, width * scale, height * scale, z))
    require(len({r[-1] for r in result}) == len(result), "Select each window just once.")
    return result


def grid(count, canvas):
    require(count > 0 and min(canvas) > 0, "No windows to arrange.")
    cols = math.ceil(math.sqrt(count))
    w, h = canvas[0] / cols, canvas[1] / math.ceil(count / cols)
    return [((i % cols) * w, (i // cols) * h, w, h, i) for i in range(count)]


def win_key(encoded):
    parts = encoded.split(":")
    require(len(parts) == 3 and all(parts), "Select a named Window Capture target.")
    return tuple(s.replace("#3A", ":").replace("#22", "#") for s in parts)


def windows_geometry(targets):
    """Match the exact OBS title, class and executable to visible top-level windows."""
    from ctypes import wintypes as wt

    user = ct.WinDLL("user32", winmode=0x800)
    kernel = ct.WinDLL("kernel32", winmode=0x800)
    dwm = ct.WinDLL("dwmapi", winmode=0x800)

    def bind(lib, name, result, *args):
        f = getattr(lib, name)
        f.argtypes = args
        f.restype = result
        return f

    H, D, B = wt.HWND, wt.DWORD, wt.BOOL
    ptr = ct.POINTER
    callback = ct.WINFUNCTYPE(B, H, wt.LPARAM)
    enum = bind(user, "EnumWindows", B, callback, wt.LPARAM)
    visible = bind(user, "IsWindowVisible", B, H)
    iconic = bind(user, "IsIconic", B, H)
    attr = bind(dwm, "DwmGetWindowAttribute", ct.c_long, H, D, ct.c_void_p, D)
    title = bind(user, "GetWindowTextW", ct.c_int, H, wt.LPWSTR, ct.c_int)
    classname = bind(user, "GetClassNameW", ct.c_int, H, wt.LPWSTR, ct.c_int)
    getpid = bind(user, "GetWindowThreadProcessId", D, H, ptr(D))
    openproc = bind(kernel, "OpenProcess", wt.HANDLE, D, B, D)
    query = bind(kernel, "QueryFullProcessImageNameW", B, wt.HANDLE, D, wt.LPWSTR, ptr(D))
    close = bind(kernel, "CloseHandle", B, wt.HANDLE)
    monitor = bind(user, "MonitorFromWindow", wt.HANDLE, H, D)
    info = bind(user, "GetMonitorInfoW", B, wt.HANDLE, ct.c_void_p)
    getclient = bind(user, "GetClientRect", B, H, ptr(wt.RECT))
    pos = bind(user, "ClientToScreen", B, H, ptr(wt.POINT))

    class Monitor(ct.Structure):
        _fields_ = [("size", D), ("bounds", wt.RECT), ("work", wt.RECT), ("flags", D)]

    def rect(r):
        return (r.left, r.top, r.right - r.left, r.bottom - r.top)

    handles = []

    @callback
    def collect(hwnd, _):
        handles.append(hwnd)
        return True

    require(enum(collect, 0), "Windows could not enumerate top-level windows.")
    keys = [win_key(target[0]) for target in targets]
    matches = [[] for _ in keys]
    for order, hwnd in enumerate(reversed(handles)):
        pid = D()
        getpid(hwnd, ct.byref(pid))
        if pid.value in (0, os.getpid()) or not visible(hwnd) or iconic(hwnd):
            continue
        text = ct.create_unicode_buffer(4096)
        cls = ct.create_unicode_buffer(512)
        if not title(hwnd, text, len(text)) or not classname(hwnd, cls, len(cls)):
            continue
        candidates = [i for i, key in enumerate(keys) if key[:2] == (text.value, cls.value)]
        if not candidates:
            continue
        cloak = D()
        if attr(hwnd, 14, ct.byref(cloak), ct.sizeof(cloak)) != 0 or cloak.value:
            continue
        process = openproc(0x1000, False, pid.value)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not process:
            continue
        try:
            path = ct.create_unicode_buffer(32768)
            size = D(len(path))
            if not query(process, 0, path, ct.byref(size)):
                continue
            exe = os.path.basename(path.value)
        finally:
            close(process)
        for i in candidates:
            if keys[i][2].casefold() != exe.casefold():
                continue
            screen = Monitor()
            screen.size = ct.sizeof(screen)
            require(info(monitor(hwnd, 0), ct.byref(screen)), "Monitor unavailable.")
            r = wt.RECT()
            if targets[i][1]:
                origin = wt.POINT()
                require(
                    getclient(hwnd, ct.byref(r)) and pos(hwnd, ct.byref(origin)), "Client area unavailable."
                )
                bounds = (origin.x, origin.y, r.right, r.bottom)
            else:
                require(attr(hwnd, 9, ct.byref(r), ct.sizeof(r)) == 0, "Frame bounds unavailable.")
                bounds = rect(r)
            matches[i].append((rect(screen.bounds), bounds, order))
    require(
        all(len(m) == 1 for m in matches), "A window is hidden, ambiguous or renamed. Reselect the targets."
    )
    return [m[0] for m in matches]


def x_command(*args):
    # No shell or user-provided program names. Never log window titles.
    try:
        return subprocess.run(
            args,
            env=dict(os.environ, LC_ALL="C"),
            text=True,
            errors="replace",
            capture_output=True,
            check=True,
            timeout=2,
        ).stdout
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError(f"{args[0]} failed. Check X11 tools, display access and window IDs.") from error


def monitors(text):
    found = []
    for width, height, x, y in re.findall(r"(\d+)(?:/\d+)?x(\d+)(?:/\d+)?([+-]\d+)([+-]\d+)", text):
        found.append((int(x), int(y), int(width), int(height)))
    return found


def x11_geometry(targets):
    require(
        os.getenv("XDG_SESSION_TYPE") != "wayland" and not os.getenv("WAYLAND_DISPLAY"),
        "Use PipeWire and the grid on Wayland.",
    )
    screens = monitors(x_command("xrandr", "--listactivemonitors"))
    stack = [
        int(n, 16)
        for n in re.findall(r"0x[0-9a-fA-F]+", x_command("xprop", "-root", "_NET_CLIENT_LIST_STACKING"))
    ]
    result = []
    for target in targets:
        token = target.split("\r\n", 1)[0]
        require(re.fullmatch(r"-?\d{1,10}", token), "Choose a valid XComposite window.")
        xid = int(token) & 0xFFFFFFFF
        require(xid and xid in stack, "Reselect an open window managed by the window manager.")
        s = x_command("xwininfo", "-id", hex(xid), "-stats")
        require("Map State: IsViewable" in s, "Switch to the target workspace before pinning.")

        def field(name):
            values = re.findall(r"^\s*" + name + r":\s*(-?\d+)\s*$", s, re.M)
            require(len(values) == 1, "Unexpected X11 window geometry.")
            return int(values[0])

        box = tuple(field(k) for k in ("Absolute upper-left X", "Absolute upper-left Y", "Width", "Height"))
        found = [screen for screen in screens if contained(box, screen)]
        require(len(found) == 1, "Keep each window inside one active XRandR monitor.")
        result.append((found[0], box, stack.index(xid)))
    return result


def requests_for(items, tile):
    kinds = []
    targets = []
    for item in items:
        source = obs.obs_sceneitem_get_source(item)
        kind = obs.obs_source_get_unversioned_id(source)
        require(
            kind in {WINDOWS, X11} | PORTAL and obs.obs_sceneitem_visible(item),
            "Use a separate scene containing only visible window captures.",
        )
        require(not obs.obs_sceneitem_locked(item), "Unlock the scene items before arranging them.")
        require(
            obs.obs_source_get_width(source) > 0 and obs.obs_source_get_height(source) > 0,
            "Wait for every window capture to start.",
        )
        crop = obs.obs_sceneitem_crop()
        obs.obs_sceneitem_get_crop(item, crop)
        require(not any((crop.top, crop.left, crop.bottom, crop.right)), "Remove scene item crops first.")
        kinds.append(kind)
        if tile:
            continue
        settings = obs.obs_source_get_settings(source)
        try:
            if kind == WINDOWS:
                require(
                    obs.obs_data_get_int(settings, "method") == 2,
                    "Select Windows Graphics Capture explicitly.",
                )
                targets.append(
                    (
                        obs.obs_data_get_string(settings, "window"),
                        obs.obs_data_get_bool(settings, "client_area"),
                    )
                )
            elif kind == X11:
                require(
                    not any(
                        obs.obs_data_get_int(settings, "cut_" + s) for s in ("top", "bot", "left", "right")
                    ),
                    "Disable source cropping for this test.",
                )
                targets.append(obs.obs_data_get_string(settings, "capture_window"))
        finally:
            obs.obs_data_release(settings)
    video = obs.obs_video_info()
    require(obs.obs_get_video_info(video), "OBS canvas unavailable.")
    canvas = video.base_width, video.base_height
    if tile:
        return grid(len(items), canvas)
    if sys.platform == "win32" and set(kinds) == {WINDOWS}:
        return layout(windows_geometry(targets), canvas)
    if sys.platform.startswith("linux") and set(kinds) == {X11}:
        return layout(x11_geometry(targets), canvas)
    raise ValueError(
        "Automatic placement needs Windows Graphics Capture or XComposite. Use Tile for PipeWire."
    )


def snapshot(items):
    saved = {}
    for item in items:
        transform = obs.obs_transform_info()
        obs.obs_sceneitem_get_info2(item, transform)
        key = obs.obs_sceneitem_get_id(item), obs.obs_source_get_uuid(obs.obs_sceneitem_get_source(item))
        saved[key] = (transform, obs.obs_sceneitem_locked(item), obs.obs_sceneitem_get_order_position(item))
    return saved


def apply(items, states):
    pairs = []
    for item in items:
        key = obs.obs_sceneitem_get_id(item), obs.obs_source_get_uuid(obs.obs_sceneitem_get_source(item))
        pairs.append((item, states[key]))
    for index, (item, (transform, locked, _)) in enumerate(sorted(pairs, key=lambda entry: entry[1][2])):
        obs.obs_sceneitem_set_locked(item, False)
        obs.obs_sceneitem_set_info2(item, transform)
        obs.obs_sceneitem_set_order_position(item, index)
        obs.obs_sceneitem_set_locked(item, locked)


def update_layout(scene_id, mode):
    require(
        not obs.obs_frontend_streaming_active() and not obs.obs_frontend_recording_active(),
        "Stop recording and streaming before changing a test layout.",
    )
    source = obs.obs_frontend_get_current_scene()
    require(source, "Choose a test scene.")
    try:
        require(obs.obs_source_get_uuid(source) == scene_id, "Scene changed. No changes applied.")
        items = obs.obs_scene_enum_items(obs.obs_scene_from_source(source))
        try:
            require(items and len(items) <= 16, "Use a test scene with 1–16 window captures.")
            current = snapshot(items)
            if mode == "restore":
                saved = _backup.get(scene_id)
                require(saved and saved.keys() == current.keys(), "No matching backup in this session.")
                desired = saved
            else:
                placements = requests_for(items, mode == "grid")
                desired = {}
                for key, (x, y, w, h, order) in zip(current, placements):
                    tr = obs.obs_transform_info()
                    tr.pos.x, tr.pos.y = float(x), float(y)
                    tr.scale.x, tr.scale.y = 1.0, 1.0
                    tr.bounds.x, tr.bounds.y = float(w), float(h)
                    tr.bounds_type = obs.OBS_BOUNDS_SCALE_INNER
                    tr.alignment = 5  # OBS_ALIGN_LEFT | OBS_ALIGN_TOP
                    tr.bounds_alignment = 0
                    tr.rot = 0.0
                    tr.crop_to_bounds = False
                    desired[key] = (tr, True, order)
            try:
                apply(items, desired)
            except Exception:
                apply(items, current)
                raise
            if mode == "restore":
                _backup.pop(scene_id, None)
            else:
                _backup[scene_id] = current
            obs.script_log(
                obs.LOG_INFO,
                (
                    "Previous layout restored."
                    if mode == "restore"
                    else "Layout applied. Review the preview before recording."
                ),
            )
        finally:
            if items is not None:
                obs.sceneitem_list_release(items)
    finally:
        obs.obs_source_release(source)


def cancel(*args):
    global _pending
    if _pending is not None:
        obs.timer_remove(finish)
        _pending = None
    return False


def finish():
    pending = _pending
    cancel()
    if pending:
        try:
            update_layout(*pending)
        except (RuntimeError, ValueError) as error:
            obs.script_log(obs.LOG_WARNING, str(error))


def start(mode):
    global _pending
    cancel()
    s = obs.obs_frontend_get_current_scene()
    if not s:
        return False
    try:
        _pending = (obs.obs_source_get_uuid(s), mode)
    finally:
        obs.obs_source_release(s)
    if mode == "native" and _delay:
        obs.script_log(obs.LOG_INFO, f"Switch to the target desktop within {_delay} seconds.")
        obs.timer_add(finish, _delay * 1000)
    else:
        finish()
    return False


def pin(*args):
    return start("native")


def tile(*args):
    return start("grid")


def restore(*args):
    return start("restore")


def script_description():
    return (
        "Experimental layout helper for OBS 33. Use a test scene with only visible, unlocked window captures. "
        "Automatic placement supports Windows Graphics Capture and X11. Use Tile for Wayland window streams. "
        "Check Script Log for messages. Restore is available until script unload or scene edits."
    )


def script_defaults(settings):
    obs.obs_data_set_default_int(settings, "delay", 5)


def script_update(settings):
    global _delay
    _delay = obs.obs_data_get_int(settings, "delay")


def script_properties():
    p = obs.obs_properties_create()
    obs.obs_properties_add_int(p, "delay", "Pin delay (seconds)", 0, 30, 1)
    obs.obs_properties_add_button(p, "pin", "Pin desktop positions after delay", pin)
    obs.obs_properties_add_button(p, "tile", "Tile selected window sources now", tile)
    obs.obs_properties_add_button(p, "cancel", "Cancel countdown", cancel)
    obs.obs_properties_add_button(p, "restore", "Restore previous layout", restore)
    return p


def script_unload():
    cancel()
    _backup.clear()
