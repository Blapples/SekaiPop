#!/usr/bin/env python3
"""macOS display brightness control using DisplayServices and CoreGraphics."""

import ctypes
import os
import sys

try:
    cg = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    cg_main = cg.CGMainDisplayID
    cg_main.restype = ctypes.c_uint32
    main_display_id = cg_main()
except Exception:
    main_display_id = 1

try:
    ds = ctypes.cdll.LoadLibrary("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices")
    _get_b = ds.DisplayServicesGetBrightness
    _get_b.argtypes = [ctypes.c_uint32, ctypes.POINTER(ctypes.c_float)]
    _get_b.restype = ctypes.c_int

    _set_b = ds.DisplayServicesSetBrightness
    _set_b.argtypes = [ctypes.c_uint32, ctypes.c_float]
    _set_b.restype = ctypes.c_int
except Exception:
    _get_b = None
    _set_b = None


def get_brightness(display_id=main_display_id):
    if _get_b is None:
        return 1.0
    val = ctypes.c_float()
    err = _get_b(display_id, ctypes.byref(val))
    if err != 0:
        return 1.0
    return max(0.0, min(1.0, float(val.value)))


def set_brightness(val, display_id=main_display_id):
    if _set_b is None:
        return False
    clamped = max(0.0, min(1.0, float(val)))
    return _set_b(display_id, ctypes.c_float(clamped)) == 0


def parse_value(arg):
    s = str(arg).strip()
    if s.endswith("%"):
        s = s[:-1]
        return float(s) / 100.0
    v = float(s)
    if v > 1.0:
        return v / 100.0
    return v


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "get"
    if cmd == "get":
        raw = "--raw" in sys.argv or "-r" in sys.argv
        b = get_brightness()
        if raw:
            print(f"{round(b * 100)} 100")
        else:
            print(f"{b:.4f}")
    elif cmd in ("get-raw", "--raw"):
        b = get_brightness()
        print(f"{round(b * 100)} 100")
    elif cmd == "max":
        print("100")
    elif cmd == "set":
        if len(sys.argv) < 3:
            sys.exit(1)
        val = parse_value(sys.argv[2])
        ok = set_brightness(val)
        sys.exit(0 if ok else 1)
    elif cmd == "up":
        step = parse_value(sys.argv[2]) if len(sys.argv) > 2 else 0.05
        cur = get_brightness()
        ok = set_brightness(min(1.0, cur + step))
        sys.exit(0 if ok else 1)
    elif cmd == "down":
        step = parse_value(sys.argv[2]) if len(sys.argv) > 2 else 0.05
        cur = get_brightness()
        ok = set_brightness(max(0.0, cur - step))
        sys.exit(0 if ok else 1)
    else:
        sys.exit(2)


if __name__ == "__main__":
    main()
