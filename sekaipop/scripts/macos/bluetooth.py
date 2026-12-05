#!/usr/bin/env python3
"""macOS Bluetooth status, list, and control helper for SekaiPop."""

import json
import os
import re
import shutil
import signal
import subprocess
import sys


def find_blueutil():
    candidates = [
        shutil.which("blueutil"),
        "/opt/homebrew/bin/blueutil",
        "/usr/local/bin/blueutil",
    ]
    for c in candidates:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


def get_bluetooth_profile():
    try:
        proc = subprocess.run(
            ["/usr/sbin/system_profiler", "SPBluetoothDataType", "-json"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=5,
            check=False,
        )
        if proc.returncode != 0 or not proc.stdout:
            return {}
        data = json.loads(proc.stdout)
        items = data.get("SPBluetoothDataType", [])
        return items[0] if items else {}
    except Exception:
        return {}


def get_pmset_batteries():
    """Reads accessory battery levels reported by macOS power management."""
    res = {}
    try:
        proc = subprocess.run(
            ["/usr/bin/pmset", "-g", "accps"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=2,
            check=False,
        )
        for line in proc.stdout.splitlines():
            line = line.strip()
            if not line.startswith("-") or "InternalBattery" in line:
                continue
            m = re.match(r"^-(.*?)(?:\s*\([^)]*\))?\s+(\d+)%", line)
            if m:
                name = m.group(1).strip()
                percent = int(m.group(2))
                res[name.lower()] = max(0, min(100, percent))
    except Exception:
        pass
    return res


def extract_battery(props):
    if not isinstance(props, dict):
        return -1

    def parse_val(raw):
        if raw is None:
            return -1
        cleaned = re.sub(r"[^0-9]", "", str(raw))
        if not cleaned:
            return -1
        try:
            val = int(cleaned)
            return max(0, min(100, val))
        except ValueError:
            return -1

    for k in ("device_batteryLevelMain", "device_batteryPercent"):
        v = parse_val(props.get(k))
        if v >= 0:
            return v

    left = parse_val(props.get("device_batteryLevelLeft"))
    right = parse_val(props.get("device_batteryLevelRight"))
    if left >= 0 and right >= 0:
        return min(left, right)
    if left >= 0:
        return left
    if right >= 0:
        return right
    return -1


def cmd_status():
    profile = get_bluetooth_profile()
    controller = profile.get("controller_properties", {})
    state = controller.get("controller_state", "")
    power_on = (state == "attrib_on")

    connected_devs = profile.get("device_connected", [])
    first_name = ""
    if connected_devs and isinstance(connected_devs, list):
        for dev in connected_devs:
            if isinstance(dev, dict) and dev:
                first_name = next(iter(dev.keys()), "")
                if first_name:
                    break

    # If controller_properties is completely missing, there is no adapter
    if not controller:
        print("bt=no\nbtdev=")
        return

    bt_val = "yes" if power_on else "no"
    btdev_val = first_name if power_on else ""
    print(f"bt={bt_val}\nbtdev={btdev_val}")


def cmd_list():
    profile = get_bluetooth_profile()
    connected_devs = profile.get("device_connected", [])
    not_connected_devs = profile.get("device_not_connected", [])
    acc_batteries = get_pmset_batteries()

    lines = []
    seen = set()

    if isinstance(connected_devs, list):
        for item in connected_devs:
            if not isinstance(item, dict):
                continue
            for name, props in item.items():
                if not isinstance(props, dict):
                    continue
                addr = (props.get("device_address") or "").replace("-", ":").upper()
                if not addr or addr in seen:
                    continue
                seen.add(addr)
                batt = extract_battery(props)
                if batt < 0:
                    batt = acc_batteries.get(name.lower(), -1)
                    if batt < 0:
                        lower_name = name.lower()
                        for k, v in acc_batteries.items():
                            if k in lower_name or lower_name in k:
                                batt = v
                                break
                lines.append(f"{addr}|1|{batt}|{name}")

    if isinstance(not_connected_devs, list):
        for item in not_connected_devs:
            if not isinstance(item, dict):
                continue
            for name, props in item.items():
                if not isinstance(props, dict):
                    continue
                addr = (props.get("device_address") or "").replace("-", ":").upper()
                if not addr or addr in seen:
                    continue
                seen.add(addr)
                lines.append(f"{addr}|0|-1|{name}")

    for line in lines:
        print(line)


def cmd_power(target="toggle"):
    bu = find_blueutil()
    if not bu:
        sys.stderr.write(
            "blueutil is required to control Bluetooth on macOS. "
            "Install it via: brew install blueutil (or manage connections in System Settings).\n"
        )
        sys.exit(1)

    arg = target.lower()
    if arg in ("on", "1"):
        state_arg = "1"
    elif arg in ("off", "0"):
        state_arg = "0"
    else:
        state_arg = "toggle"

    res = subprocess.run([bu, "-p", state_arg], check=False)
    sys.exit(res.returncode)


def is_connected(bu, address):
    try:
        res = subprocess.run(
            [bu, "--is-connected", address],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
            check=False,
        )
        return res.stdout.strip() == "1"
    except Exception:
        return False


def run_bounded(cmd, timeout_s):
    proc = subprocess.Popen(cmd, start_new_session=True)
    try:
        return proc.wait(timeout=timeout_s)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            proc.kill()
        proc.wait()
        raise


def cmd_connect(address):
    if not address:
        sys.stderr.write("Usage: bluetooth.py connect <address>\n")
        sys.exit(1)

    bu = find_blueutil()
    if not bu:
        sys.stderr.write(
            "blueutil is required to connect Bluetooth devices on macOS. "
            "Install it via: brew install blueutil (or manage connections in System Settings).\n"
        )
        sys.exit(1)

    try:
        rc = run_bounded([bu, "--connect", address], 12)
        sys.exit(rc)
    except subprocess.TimeoutExpired:
        if is_connected(bu, address):
            sys.exit(0)
        sys.stderr.write(f"Timed out connecting to {address}\n")
        sys.exit(1)


def cmd_disconnect(address):
    if not address:
        sys.stderr.write("Usage: bluetooth.py disconnect <address>\n")
        sys.exit(1)

    bu = find_blueutil()
    if not bu:
        sys.stderr.write(
            "blueutil is required to disconnect Bluetooth devices on macOS. "
            "Install it via: brew install blueutil (or manage connections in System Settings).\n"
        )
        sys.exit(1)

    try:
        rc = run_bounded([bu, "--disconnect", address], 3.5)
        sys.exit(rc)
    except subprocess.TimeoutExpired:
        if not is_connected(bu, address):
            sys.exit(0)
        sys.stderr.write(
            f"Could not disconnect {address} (BLE/HID devices must be disconnected in Bluetooth Settings).\n"
        )
        sys.exit(1)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"

    if cmd == "status":
        cmd_status()
    elif cmd == "list":
        cmd_list()
    elif cmd == "power":
        target = sys.argv[2] if len(sys.argv) > 2 else "toggle"
        cmd_power(target)
    elif cmd == "connect":
        address = sys.argv[2] if len(sys.argv) > 2 else ""
        cmd_connect(address)
    elif cmd == "disconnect":
        address = sys.argv[2] if len(sys.argv) > 2 else ""
        cmd_disconnect(address)
    else:
        sys.stderr.write(f"Unknown command: {cmd}\n")
        sys.exit(1)


if __name__ == "__main__":
    main()
