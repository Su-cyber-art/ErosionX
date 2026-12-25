#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""
erosionx-bridge.py — Zero-dependency Mac CLI & USB Port Forwarder for ErosionX Read-Write Agent Bridge.

Features:
  • Direct USB wire connection via macOS built-in /var/run/usbmuxd (NO brew / libimobiledevice / pip required!)
  • Optional Wi-Fi LAN connection via --host <iphone-ip>
  • Read & Discovery Subcommands:
      devices                                List USB-connected iPhones/iPads via usbmuxd
      info                                   Device, OS build, exploit route, R/W policy & CSStore2 status
      apps [-k kind] [-q kw]                 List CSStore2 app/group/plugin/system containers
      ls [path_or_shorthand]                 List directory (e.g. prefs, springboard, app:com.tencent.xin)
      cat <path> [-f fmt] [-o out]           Read/decode binary bplist->JSON, text, hex, or download raw bytes
      find [path] [-q kw] [-w sec]           Recursive file search or recent-write hunt (--within-sec 30)
      sql <db_path> [SQL] [--write]          Zero-lock read SQLite query (or guarded RW exec with --write)
      snap [path] [-l A]                     Capture in-memory baseline snapshot A on iPhone (<50ms)
      diff [-b A]                            Diff live filesystem & Plist keys against baseline snapshot A
      forward [-L 18088]                     Local TCP forwarder (127.0.0.1:18088 -> USB iPhone:18088)
  • Write & Tweak Subcommands:
      put <local_or_-> <remote_path>         Upload/overwrite file in-place (F_FULLFSYNC + auto .erosionx.bak)
      plist-set <plist> <key> <val> [-t ..]  Losslessly set Plist key/keyPath + flush cfprefsd + Darwin notify
      plist-del <plist> <key>                Remove Plist key/keyPath + flush cfprefsd
      mkdir <remote_path>                    Create directory (with intermediate parents)
      rm <remote_path>                       Guarded delete file or directory
      mv <src> <dst> [--copy | --clone]      Move/rename, copy, or zero-space APFS clonefile
      chmod <octal_mode> <remote_path>       Change POSIX file/folder permissions (e.g. 0755, 0644, 0555)
      adlock <lock|unlock> <remote_path>     Wipe + apply/remove 0555 + .erosion_adlock splash-ad lock
      restore <remote_path>                  Roll back file from <remote_path>.erosionx.bak in-place
      notify <darwin_notification>           Post Darwin Notification on device
      respring                               Trigger SpringBoard respring on device
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import plistlib
import select
import socket
import struct
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Dict, List, Optional, Tuple

USBMUXD_SOCKET = "/var/run/usbmuxd"
DEFAULT_BRIDGE_PORT = 18088


# ---------------------------------------------------------------------------
# Native macOS /var/run/usbmuxd USB Client (0 external dependencies)
# ---------------------------------------------------------------------------

def _usbmux_recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("Unexpected EOF from /var/run/usbmuxd")
        buf.extend(chunk)
    return bytes(buf)


def _usbmux_rpc(payload: Dict[str, Any], tag: int = 1) -> Tuple[socket.socket, Dict[str, Any]]:
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(6.0)
    sock.connect(USBMUXD_SOCKET)
    req = dict(payload)
    req.setdefault("ProgName", "ErosionXBridge")
    req.setdefault("ClientVersionString", "1.5.0")
    body = plistlib.dumps(req, fmt=plistlib.FMT_XML)
    header = struct.pack("<IIII", 16 + len(body), 1, 8, tag)
    sock.sendall(header + body)
    resp_hdr = _usbmux_recv_exact(sock, 16)
    length, _ver, mtype, _rtag = struct.unpack("<IIII", resp_hdr)
    if mtype != 8 or length < 16:
        sock.close()
        raise RuntimeError(f"Unexpected usbmuxd packet type={mtype} len={length}")
    resp_body = _usbmux_recv_exact(sock, length - 16)
    return sock, plistlib.loads(resp_body)


def usbmux_list_devices(usb_only: bool = True) -> List[Dict[str, Any]]:
    sock, resp = _usbmux_rpc({"MessageType": "ListDevices"})
    sock.close()
    out: List[Dict[str, Any]] = []
    for entry in resp.get("DeviceList", []):
        props = entry.get("Properties", {})
        conn_type = props.get("ConnectionType", "")
        if usb_only and conn_type != "USB":
            continue
        out.append({
            "deviceID": entry.get("DeviceID"),
            "udid": props.get("SerialNumber", ""),
            "connectionType": conn_type,
            "productID": props.get("ProductID"),
            "usbSpeed": props.get("ConnectionSpeed"),
        })
    return out


def usbmux_connect(device_id: int, port: int) -> socket.socket:
    net_port = ((port & 0xFF) << 8) | ((port >> 8) & 0xFF)  # htons(port)
    sock, resp = _usbmux_rpc({
        "MessageType": "Connect",
        "DeviceID": int(device_id),
        "PortNumber": net_port,
    })
    num = resp.get("Number", -1)
    if num != 0:
        sock.close()
        if num == 3:
            raise ConnectionRefusedError(
                f"Connection refused on iPhone port {port}. "
                "Open ErosionX -> 'Mac 联机探测与读写桥' and tap Start first."
            )
        raise ConnectionError(f"usbmuxd Connect failed with code {num}")
    sock.settimeout(45.0)
    return sock


# ---------------------------------------------------------------------------
# HTTP/1.1 Client over USB (usbmuxd) or Wi-Fi LAN
# ---------------------------------------------------------------------------

class BridgeClient:
    def __init__(self, pin: str, host: Optional[str] = None, port: int = DEFAULT_BRIDGE_PORT, udid: Optional[str] = None):
        self.pin = pin.strip()
        self.host = host.strip() if host else None
        self.port = port
        self.udid = udid.strip() if udid else None

    def _pick_usb_device(self) -> Dict[str, Any]:
        devices = usbmux_list_devices(usb_only=True)
        if not devices:
            devices = usbmux_list_devices(usb_only=False)
        if not devices:
            raise RuntimeError(
                "No USB/mux-connected iPhone detected in /var/run/usbmuxd. "
                "Plug in your iPhone (unlock & Trust This Computer), or pass --host <iPhone-LAN-IP>."
            )
        if self.udid:
            for d in devices:
                if d["udid"].lower() == self.udid.lower():
                    return d
            raise RuntimeError(f"Device UDID {self.udid} not found among {[d['udid'] for d in devices]}")
        return devices[0]

    def request_raw(
        self,
        method: str,
        target_path: str,
        body: Optional[bytes] = None,
        content_type: str = "application/octet-stream",
    ) -> Tuple[int, Dict[str, str], bytes]:
        if not self.pin:
            raise ValueError("6-digit PIN is required (--pin <PIN> or EROSIONX_PIN env var).")

        payload = body if body is not None else b""
        basic = base64.b64encode(f"erosionx:{self.pin}".encode("utf-8")).decode("ascii")
        if self.host:
            url = f"http://{self.host}:{self.port}{target_path}"
            req = urllib.request.Request(url, data=body, method=method)
            req.add_header("X-ErosionX-PIN", self.pin)
            req.add_header("Authorization", f"Basic {basic}")
            if body is not None:
                req.add_header("Content-Type", content_type)
                req.add_header("Content-Length", str(len(payload)))
            try:
                with urllib.request.urlopen(req, timeout=45) as resp:
                    hdrs = {k.lower(): v for k, v in resp.headers.items()}
                    return resp.status, hdrs, resp.read()
            except urllib.error.HTTPError as e:
                hdrs = {k.lower(): v for k, v in e.headers.items()}
                return e.code, hdrs, e.read()

        dev = self._pick_usb_device()
        sock = usbmux_connect(dev["deviceID"], self.port)
        try:
            hdr_lines = [
                f"{method} {target_path} HTTP/1.1",
                f"Host: 127.0.0.1:{self.port}",
                f"X-ErosionX-PIN: {self.pin}",
                f"Authorization: Basic {basic}",
            ]
            if body is not None:
                hdr_lines.append(f"Content-Type: {content_type}")
                hdr_lines.append(f"Content-Length: {len(payload)}")
            hdr_lines.append("Connection: close")
            raw_hdr = ("\r\n".join(hdr_lines) + "\r\n\r\n").encode("utf-8")
            sock.sendall(raw_hdr)
            if payload:
                sock.sendall(payload)

            buf = bytearray()
            while True:
                chunk = sock.recv(65536)
                if not chunk:
                    break
                buf.extend(chunk)
        finally:
            sock.close()

        sep = buf.find(b"\r\n\r\n")
        if sep < 0:
            raise RuntimeError("Invalid HTTP response from iPhone bridge")
        hdr_text = bytes(buf[:sep]).decode("iso-8859-1", errors="replace")
        resp_body = bytes(buf[sep + 4:])
        lines = hdr_text.split("\r\n")
        status_parts = lines[0].split(" ", 2)
        status = int(status_parts[1]) if len(status_parts) >= 2 else 500
        headers: Dict[str, str] = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()
        return status, headers, resp_body

    def request_json(
        self,
        method: str,
        route: str,
        params: Optional[Dict[str, Any]] = None,
        json_body: Optional[Dict[str, Any]] = None,
        raw_body: Optional[bytes] = None,
        content_type: str = "application/octet-stream",
    ) -> Dict[str, Any]:
        qs = ""
        if params:
            clean = {k: str(v) for k, v in params.items() if v is not None}
            if clean:
                qs = "?" + urllib.parse.urlencode(clean)
        body_bytes = raw_body
        ct = content_type
        if json_body is not None:
            body_bytes = json.dumps(json_body, ensure_ascii=False).encode("utf-8")
            ct = "application/json; charset=utf-8"
        status, _hdrs, resp_body = self.request_raw(method, route + qs, body=body_bytes, content_type=ct)
        try:
            parsed = json.loads(resp_body.decode("utf-8", errors="replace"))
        except Exception:
            raise RuntimeError(f"HTTP {status}: {resp_body[:400].decode('utf-8', errors='replace')}")
        if status >= 400 or not parsed.get("ok", True):
            err = parsed.get("error", f"HTTP {status}")
            raise RuntimeError(f"Bridge error ({status}): {err}")
        return parsed


# ---------------------------------------------------------------------------
# Local TCP -> USB Port Forwarder (Built-in mini-iproxy)
# ---------------------------------------------------------------------------

def _pipe_sockets(src: socket.socket, dst: socket.socket) -> None:
    try:
        while True:
            r, _, _ = select.select([src], [], [], 60.0)
            if not r:
                continue
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except Exception:
        pass
    finally:
        for s in (src, dst):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except Exception:
                pass
            try:
                s.close()
            except Exception:
                pass


def run_usb_port_forwarder(local_port: int, remote_port: int, udid: Optional[str]) -> None:
    devices = usbmux_list_devices(usb_only=True) or usbmux_list_devices(usb_only=False)
    if not devices:
        raise RuntimeError("No connected iOS device found in /var/run/usbmuxd.")
    target = devices[0]
    if udid:
        matches = [d for d in devices if d["udid"].lower() == udid.lower()]
        if not matches:
            raise RuntimeError(f"UDID {udid} not found.")
        target = matches[0]

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", local_port))
    srv.listen(32)
    print(
        f"[*] Forwarding http://127.0.0.1:{local_port}  ==>  USB iPhone ({target['udid']}) :{remote_port}\n"
        f"    Open http://127.0.0.1:{local_port} in Safari/Chrome (username: erosionx, password: <6-digit PIN>).\n"
        f"    Press Ctrl+C to stop."
    )
    try:
        while True:
            client_sock, _addr = srv.accept()
            try:
                usb_sock = usbmux_connect(target["deviceID"], remote_port)
            except Exception as e:
                print(f"[!] USB connect failed: {e}", file=sys.stderr)
                client_sock.close()
                continue
            threading.Thread(target=_pipe_sockets, args=(client_sock, usb_sock), daemon=True).start()
            threading.Thread(target=_pipe_sockets, args=(usb_sock, client_sock), daemon=True).start()
    except KeyboardInterrupt:
        print("\n[*] Stopped forwarder.")
    finally:
        srv.close()


# ---------------------------------------------------------------------------
# Helpers & CLI Entrypoint
# ---------------------------------------------------------------------------

def _fmt_size(n: int) -> str:
    val = float(max(0, n))
    for unit in ("B", "KB", "MB", "GB"):
        if val < 1024.0 or unit == "GB":
            return f"{int(val)} B" if unit == "B" else f"{val:.1f} {unit}"
        val /= 1024.0
    return f"{n} B"


def _parse_typed_cli_value(raw_val: str, val_type: str) -> Any:
    if val_type in ("auto", "json"):
        try:
            return json.loads(raw_val)
        except Exception:
            if val_type == "json":
                raise ValueError(f"Invalid JSON literal for --type json: {raw_val}")
            return raw_val
    if val_type == "bool":
        low = raw_val.strip().lower()
        if low in ("true", "1", "yes", "on"):
            return True
        if low in ("false", "0", "no", "off"):
            return False
        raise ValueError(f"Invalid boolean literal: {raw_val}")
    if val_type == "int":
        return int(raw_val.strip(), 0)
    if val_type == "float":
        return float(raw_val.strip())
    return raw_val


def main() -> int:
    p = argparse.ArgumentParser(description="ErosionX Mac Read-Write Agent Bridge CLI (USB usbmuxd & LAN)")
    p.add_argument("--pin", default=os.environ.get("EROSIONX_PIN", ""), help="6-digit PIN shown in ErosionX (or EROSIONX_PIN)")
    p.add_argument("--host", default=os.environ.get("EROSIONX_HOST", ""), help="Optional iPhone Wi-Fi IP (omit for direct USB)")
    p.add_argument("--port", type=int, default=DEFAULT_BRIDGE_PORT, help=f"Bridge port (default: {DEFAULT_BRIDGE_PORT})")
    p.add_argument("--udid", default="", help="Optional specific USB device UDID")
    p.add_argument("--json", action="store_true", help="Emit raw JSON output")

    sub = p.add_subparsers(dest="cmd", required=True)

    # Read / Inspect / Diff
    sub.add_parser("devices", help="List USB-connected iPhones/iPads via /var/run/usbmuxd")
    sub.add_parser("info", help="Query iPhone model, OS build, exploit route, write policy & CSStore2 status")

    sp_apps = sub.add_parser("apps", help="List app, AppGroup, plugin & system containers")
    sp_apps.add_argument("-k", "--kind", default="all", choices=["all", "app", "group", "plugin", "system"])
    sp_apps.add_argument("-q", "--query", default="")
    sp_apps.add_argument("--xattr", action="store_true", help="Resolve unindexed AppGroup IDs via xattr")

    sp_ls = sub.add_parser("ls", help="List directory (e.g. prefs, springboard, app:com.tencent.xin)")
    sp_ls.add_argument("path", nargs="?", default="prefs")

    sp_cat = sub.add_parser("cat", help="Read/decode file (bplist->JSON, UTF-8 text, hex, or raw download)")
    sp_cat.add_argument("path")
    sp_cat.add_argument("-f", "--format", default="auto", choices=["auto", "plist_json", "text", "hex", "raw"])
    sp_cat.add_argument("-o", "--output", default="", help="Save raw output to local file")

    sp_find = sub.add_parser("find", help="Search files recursively inside container/directory")
    sp_find.add_argument("path", nargs="?", default="prefs")
    sp_find.add_argument("-q", "--query", default="")
    sp_find.add_argument("-d", "--depth", type=int, default=5)
    sp_find.add_argument("-w", "--within-sec", type=float, default=None, help="Only files modified within N seconds")

    sp_sql = sub.add_parser("sql", help="SQLite schema & query inspector (pass --write for UPDATE/INSERT/DELETE)")
    sp_sql.add_argument("path")
    sp_sql.add_argument("query", nargs="?", default="")
    sp_sql.add_argument("--write", action="store_true", help="Execute guarded RW SQL mutation (creates .erosionx.bak)")
    sp_sql.add_argument("--no-backup", action="store_true", help="Skip creating .erosionx.bak before --write")

    sp_snap = sub.add_parser("snap", help="Capture in-memory baseline snapshot A on iPhone")
    sp_snap.add_argument("path", nargs="?", default="prefs")
    sp_snap.add_argument("-l", "--label", default="A")
    sp_snap.add_argument("-d", "--depth", type=int, default=5)

    sp_diff = sub.add_parser("diff", help="Diff live filesystem & Plist keys against baseline snapshot")
    sp_diff.add_argument("-b", "--base", default="A")

    sp_fwd = sub.add_parser("forward", help="Forward local TCP port to USB iPhone bridge port")
    sp_fwd.add_argument("-L", "--local-port", type=int, default=DEFAULT_BRIDGE_PORT)

    # Write / Mutate / Tweak
    sp_put = sub.add_parser("put", help="Upload or write file in-place (pwrite + F_FULLFSYNC + auto .erosionx.bak)")
    sp_put.add_argument("src", help="Local file path, '-' for stdin, or omit with --text", nargs="?")
    sp_put.add_argument("remote_path", help="Destination path or shorthand on iPhone")
    sp_put.add_argument("--text", default=None, help="Write inline UTF-8 string directly without a local file")
    sp_put.add_argument("--mkdirs", action="store_true", help="Create parent directories if missing")
    sp_put.add_argument("--no-backup", action="store_true", help="Do not create .erosionx.bak before overwriting")
    sp_put.add_argument("--allow-empty", action="store_true", help="Allow writing a 0-byte empty file")

    sp_pset = sub.add_parser("plist-set", help="Losslessly set Plist key/keyPath + flush cfprefsd")
    sp_pset.add_argument("path", help="Plist path (e.g. prefs/com.apple.springboard.plist)")
    sp_pset.add_argument("key", help="Exact key name (or dot-separated keyPath when --nested is passed)")
    sp_pset.add_argument("value", help="Value to assign")
    sp_pset.add_argument("-t", "--type", default="auto", choices=["auto", "bool", "int", "float", "string", "json", "base64", "hex", "date"])
    sp_pset.add_argument("--nested", action="store_true", help="Split key by '.' into nested dictionary path")
    sp_pset.add_argument("--format", default="", choices=["", "binary", "xml"], help="Force output plist format")
    sp_pset.add_argument("--notify", default="", help="Optional extra Darwin notification to post")
    sp_pset.add_argument("--no-flush", action="store_true", help="Skip automatic cfprefsd flush")
    sp_pset.add_argument("--no-backup", action="store_true", help="Skip .erosionx.bak creation")

    sp_pdel = sub.add_parser("plist-del", help="Delete Plist key/keyPath + flush cfprefsd")
    sp_pdel.add_argument("path", help="Plist path")
    sp_pdel.add_argument("key", help="Exact key name (or dot-separated keyPath when --nested is passed)")
    sp_pdel.add_argument("--nested", action="store_true", help="Split key by '.' into nested dictionary path")
    sp_pdel.add_argument("--notify", default="", help="Optional extra Darwin notification to post")
    sp_pdel.add_argument("--no-flush", action="store_true", help="Skip automatic cfprefsd flush")
    sp_pdel.add_argument("--no-backup", action="store_true", help="Skip .erosionx.bak creation")

    sp_mkdir = sub.add_parser("mkdir", help="Create directory on iPhone")
    sp_mkdir.add_argument("path")

    sp_rm = sub.add_parser("rm", help="Guarded delete of file or directory on iPhone")
    sp_rm.add_argument("path")

    sp_mv = sub.add_parser("mv", help="Move/rename, copy, or APFS zero-space clonefile on iPhone")
    sp_mv.add_argument("src")
    sp_mv.add_argument("dst")
    sp_mv.add_argument("--copy", action="store_true", help="Copy instead of move")
    sp_mv.add_argument("--clone", action="store_true", help="Zero-space APFS clonefile instead of move")
    sp_mv.add_argument("--overwrite", action="store_true", help="Overwrite destination if it exists")

    sp_chmod = sub.add_parser("chmod", help="Set POSIX octal permissions (e.g. 0755, 0644, 0555, 0444)")
    sp_chmod.add_argument("mode", help="Octal mode such as 0755 or 0555")
    sp_chmod.add_argument("path")

    sp_adlock = sub.add_parser("adlock", help="Wipe + apply or remove 0555 + .erosion_adlock splash-ad lock")
    sp_adlock.add_argument("action", choices=["lock", "unlock"])
    sp_adlock.add_argument("path")

    sp_restore = sub.add_parser("restore", help="Restore file in-place from <path>.erosionx.bak")
    sp_restore.add_argument("path")
    sp_restore.add_argument("--remove-bak", action="store_true", help="Delete .erosionx.bak after successful restore")

    sp_notify = sub.add_parser("notify", help="Post Darwin notification on iPhone")
    sp_notify.add_argument("name")

    sub.add_parser("respring", help="Trigger SpringBoard respring on iPhone")

    args = p.parse_args()

    if args.cmd == "devices":
        devs = usbmux_list_devices(usb_only=False)
        if args.json:
            print(json.dumps(devs, indent=2, ensure_ascii=False))
        elif not devs:
            print("No iOS devices currently visible in /var/run/usbmuxd.")
        else:
            for d in devs:
                print(f"[{d['connectionType']}] UDID={d['udid']}  DeviceID={d['deviceID']}")
        return 0

    if args.cmd == "forward":
        run_usb_port_forwarder(args.local_port, args.port, args.udid or None)
        return 0

    client = BridgeClient(pin=args.pin, host=args.host or None, port=args.port, udid=args.udid or None)

    if args.cmd == "info":
        data = client.request_json("GET", "/api/v1/info")
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "apps":
        data = client.request_json("GET", "/api/v1/containers", {
            "kind": args.kind,
            "q": args.query,
            "resolve_xattr": "1" if args.xattr else "0",
        })
        if args.json:
            print(json.dumps(data, indent=2, ensure_ascii=False))
        else:
            for c in data.get("containers", []):
                print(f"[{c['kind']:6s}] {c['displayName']} ({c['identifier']})\n         {c['path']}")
            print(f"\nTotal: {data.get('count', 0)} container(s)")
        return 0

    if args.cmd == "ls":
        data = client.request_json("GET", "/api/v1/list", {"path": args.path})
        if args.json:
            print(json.dumps(data, indent=2, ensure_ascii=False))
        else:
            print(f"# {data.get('path')} ({data.get('count', 0)} items)")
            for it in data.get("items", []):
                tag = "DIR " if it["kind"] == "dir" else ("LINK" if it["kind"] == "symlink" else "FILE")
                sz = "" if it["kind"] == "dir" else f"  {_fmt_size(it['size']):>9s}"
                flags = (" [adlock]" if it.get("isAdLocked") else "") + (" [bak]" if it.get("hasBackup") else "")
                print(f"  {tag}  {it['modeOctal']}{sz}  {it['name']}{flags}")
        return 0

    if args.cmd == "cat":
        if args.format == "raw" or args.output:
            qs = "?" + urllib.parse.urlencode({"path": args.path, "format": "raw"})
            status, _hdrs, raw = client.request_raw("GET", "/api/v1/read" + qs)
            if status >= 400:
                raise RuntimeError(f"HTTP {status}: {raw.decode('utf-8', errors='replace')}")
            if args.output:
                with open(args.output, "wb") as f:
                    f.write(raw)
                print(f"Saved {len(raw)} bytes -> {args.output}")
            else:
                sys.stdout.buffer.write(raw)
            return 0

        data = client.request_json("GET", "/api/v1/read", {"path": args.path, "format": args.format})
        if args.json or data.get("detectedFormat") == "plist":
            print(json.dumps(data.get("plist", data) if not args.json and "plist" in data else data, indent=2, ensure_ascii=False))
        elif "text" in data:
            print(data["text"], end="" if data["text"].endswith("\n") else "\n")
        else:
            print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "find":
        data = client.request_json("GET", "/api/v1/search", {
            "path": args.path,
            "q": args.query,
            "max_depth": args.depth,
            "within_sec": args.within_sec,
        })
        if args.json:
            print(json.dumps(data, indent=2, ensure_ascii=False))
        else:
            for it in data.get("items", []):
                print(f"[{it['kind']:4s}] {_fmt_size(it['size']):>9s}  {it['path']}")
            print(f"\nMatches: {data.get('count', 0)}")
        return 0

    if args.cmd == "sql":
        if args.write:
            if not args.query:
                raise ValueError("--write requires a non-empty SQL statement.")
            data = client.request_json("POST", "/api/v1/sqlite/exec", json_body={
                "path": args.path,
                "sql": args.query,
                "backup": not args.no_backup,
            })
        else:
            data = client.request_json("GET", "/api/v1/sqlite", {"path": args.path, "sql": args.query})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "snap":
        data = client.request_json("POST", "/api/v1/snapshot", {
            "path": args.path,
            "label": args.label,
            "max_depth": args.depth,
            "plists": "1",
        })
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "diff":
        data = client.request_json("GET", "/api/v1/diff", {"base": args.base, "plists": "1"})
        if args.json:
            print(json.dumps(data, indent=2, ensure_ascii=False))
        else:
            rep = data["report"]
            print(
                f"=== Diff vs [{rep['baseSnapshot']['id']}] ({rep['targetPath']}) in {rep['elapsedMs']}ms ===\n"
                f"Plist Key Changes: {rep['plistKeyDiffCount']} | "
                f"Added: {rep['addedCount']} | Modified: {rep['modifiedCount']} | Removed: {rep['removedCount']}\n"
            )
            for kd in rep.get("plistDiffs", []):
                print(f"  [PLIST {kd['changeKind'].upper()}] {kd['relativeFile']} :: {kd['keyPath']}")
                print(f"      {kd['oldValue']}  ==>  {kd['newValue']}")
            for fd in rep.get("addedFiles", []):
                print(f"  [+ADDED   {fd['itemKind']}] {fd['relativePath']} ({_fmt_size(fd.get('newSize') or 0)})")
            for fd in rep.get("modifiedFiles", []):
                print(f"  [~CHANGED {fd['itemKind']}] {fd['relativePath']} ({_fmt_size(fd.get('oldSize') or 0)} -> {_fmt_size(fd.get('newSize') or 0)})")
            for fd in rep.get("removedFiles", []):
                print(f"  [-REMOVED {fd['itemKind']}] {fd['relativePath']}")
        return 0

    # --- Write Commands ---

    if args.cmd == "put":
        if args.text is not None:
            payload = args.text.encode("utf-8")
        elif args.src == "-":
            payload = sys.stdin.buffer.read()
        elif args.src:
            with open(args.src, "rb") as f:
                payload = f.read()
        else:
            raise ValueError("Provide a local file path, '-' for stdin, or --text '...'")
        params: Dict[str, Any] = {
            "path": args.remote_path,
            "mkdirs": "1" if args.mkdirs else "0",
            "allow_empty": "1" if args.allow_empty else "0",
        }
        if args.no_backup:
            params["backup"] = "0"
        data = client.request_json("POST", "/api/v1/write", params=params, raw_body=payload)
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "plist-set":
        typed_val = _parse_typed_cli_value(args.value, args.type)
        change: Dict[str, Any] = {
            "key": args.key,
            "splitDots": bool(args.nested),
            "action": "set",
            "type": args.type,
            "value": typed_val,
        }
        body_obj: Dict[str, Any] = {
            "path": args.path,
            "flushCfprefsd": not args.no_flush,
            "changes": [change],
        }
        if args.no_backup:
            body_obj["backup"] = False
        if args.format:
            body_obj["plistFormat"] = args.format
        if args.notify:
            body_obj["darwinNotify"] = [args.notify]
        data = client.request_json("POST", "/api/v1/plist/set", json_body=body_obj)
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "plist-del":
        change = {
            "key": args.key,
            "splitDots": bool(args.nested),
            "action": "delete",
        }
        body_obj = {
            "path": args.path,
            "flushCfprefsd": not args.no_flush,
            "changes": [change],
        }
        if args.no_backup:
            body_obj["backup"] = False
        if args.notify:
            body_obj["darwinNotify"] = [args.notify]
        data = client.request_json("POST", "/api/v1/plist/set", json_body=body_obj)
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "mkdir":
        data = client.request_json("POST", "/api/v1/mkdir", json_body={"path": args.path})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "rm":
        data = client.request_json("POST", "/api/v1/delete", json_body={"path": args.path})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "mv":
        op = "clone" if args.clone else ("copy" if args.copy else "move")
        data = client.request_json("POST", "/api/v1/move", json_body={
            "src": args.src,
            "dst": args.dst,
            "op": op,
            "overwrite": bool(args.overwrite),
        })
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "chmod":
        data = client.request_json("POST", "/api/v1/chmod", json_body={"path": args.path, "mode": args.mode})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "adlock":
        data = client.request_json("POST", "/api/v1/chmod", json_body={"path": args.path, "adlock": args.action})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "restore":
        data = client.request_json("POST", "/api/v1/restore-backup", json_body={
            "path": args.path,
            "removeBackup": bool(args.remove_bak),
        })
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "notify":
        data = client.request_json("POST", "/api/v1/notify", json_body={"name": args.name})
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    if args.cmd == "respring":
        data = client.request_json("POST", "/api/v1/respring")
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return 0

    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        raise SystemExit(1)
