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
    for _ in range(60):
        try:
            result = read()
            if result:
                return result
        except ValueError:
            pass
        time.sleep(0.1)
    raise RuntimeError("Native test window could not be located on this desktop.")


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
    process = subprocess.Popen(["xmessage", "-title", TITLE, "-geometry", "320x180+50+70", "Test"])

    def lookup():
        match = re.search(r'(0x[0-9a-fA-F]+) "' + TITLE + '"', pd.x_command("xwininfo", "-root", "-tree"))
        if match:
            return pd.x11_geometry([str(int(match[1], 16))])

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
