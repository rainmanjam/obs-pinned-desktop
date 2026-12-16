"""Smoke-test the native geometry readers on disposable GitHub-hosted desktops."""

from pathlib import Path
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "prototypes"))
import pinned_desktop as pd

TITLE = "PinnedDesktopGeometryProbe"


def wait_for(read):
    last_error = None
    for _ in range(100):
        try:
            result = read()
            if result:
                return result
        except ValueError as error:
            last_error = error
        time.sleep(0.1)
    raise RuntimeError(f"Timed out waiting for {read.__name__} on the test desktop.") from last_error


def windows():
    # The probe runs in its own process. No existing windows are moved.
    import tkinter as tk

    if "--window" in sys.argv:
        root = tk.Tk()
        root.title(TITLE)
        root.geometry("320x180+50+70")
        root.after(15000, root.destroy)
        root.mainloop()
        return
    process = subprocess.Popen([sys.executable, __file__, "--window"])
    try:
        key = TITLE + ":TkTopLevel:" + os.path.basename(sys.executable)
        screen, rect, z = wait_for(lambda: pd.windows_geometry([(key, True)]))[0]
        assert pd.contained(rect, screen) and rect[2:] == (320, 180), (screen, rect, z)
        print("Windows client geometry", rect)
    finally:
        process.terminate()
        process.wait()


def linux():
    # Xvfb starts before Openbox. Wait until the WM publishes its EWMH identity
    # and supports the stacking property before asking it to manage our client.
    def window_manager_ready():
        root = pd.x_command("xprop", "-root", "_NET_SUPPORTING_WM_CHECK", "_NET_SUPPORTED")
        return re.search(r"_NET_SUPPORTING_WM_CHECK\(WINDOW\).*0x[1-9a-fA-F]", root) and (
            "_NET_CLIENT_LIST_STACKING" in root
        )

    wait_for(window_manager_ready)
    process = subprocess.Popen(["xmessage", "-title", TITLE, "-geometry", "320x180+50+70", "Test"])

    def lookup():
        if process.poll() is not None:
            raise RuntimeError(f"xmessage exited with {process.returncode}")
        # Ignore decorations with the same title. Only the EWMH client ID
        # corresponds to the XComposite source saved in OBS.
        clients = pd.x_command("xprop", "-root", "_NET_CLIENT_LIST_STACKING")
        for xid in re.findall(r"0x[0-9a-fA-F]+", clients):
            names = pd.x_command("xprop", "-id", xid, "WM_NAME", "_NET_WM_NAME")
            if f'"{TITLE}"' in names:
                return pd.x11_geometry([str(int(xid, 16))])

    try:
        screen, rect, z = wait_for(lookup)[0]
        assert pd.contained(rect, screen) and rect[2:] == (320, 180), (screen, rect, z)
        print("X11 client geometry", rect)
    finally:
        process.terminate()
        process.wait()


if __name__ == "__main__":
    if sys.platform == "win32":
        windows()
    elif sys.platform.startswith("linux"):
        linux()
    else:
        raise SystemExit("This test requires a Windows or Linux desktop.")
