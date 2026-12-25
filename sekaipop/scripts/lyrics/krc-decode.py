#!/usr/bin/env python3
"""Kugou KRC -> text.

The payload from lyrics.kugou.com (fmt=krc) is base64 of:

    "krc1" + XOR(16-byte table) [+ zlib deflate]

The XOR table is in every client that plays these files; it is only there so a
lyric file is not readable with strings(1). The deflate is real on newer
payloads and absent on older ones, so a failure to inflate is not an error - it
just means the XOR result is already the text.

Usage: krc-decode.py <base64>   ->  the KRC text on stdout
"""
import base64
import json
import re
import sys
import zlib

KEY = bytes((0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47,
             0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69))


def lrc_stamp(ms):
    ms = max(0, int(ms))
    return "%02d:%06.3f" % (ms // 60000, (ms % 60000) / 1000.0)


def krc_translation(text):
    """KRC [language:...] carries a base64 JSON translation layer. Its rows line up 1:1
    with the timed KRC rows, so pair them by row position and emit ordinary LRC stamps."""
    m = re.search(r"\[language:([^\]]+)\]", text)
    if not m:
        return ""
    try:
        raw = base64.b64decode(m.group(1) + "=" * (-len(m.group(1)) % 4)).decode("utf-8", "replace")
        doc = json.loads(raw)
    except Exception:
        return ""
    blocks = doc.get("content") if isinstance(doc, dict) else None
    if not isinstance(blocks, list):
        return ""
    block = next((b for b in blocks if isinstance(b, dict) and b.get("type") == 1 and b.get("language") == 0), None)
    if block is None:
        block = next((b for b in blocks if isinstance(b, dict) and b.get("type") == 1), None)
    if not block:
        return ""
    rows = block.get("lyricContent")
    if not isinstance(rows, list):
        return ""
    timed = []
    for line in text.splitlines():
        hm = re.match(r"^\[(\d+),(\d+)\]", line)
        if hm:
            timed.append(int(hm.group(1)))
    if len(timed) != len(rows):
        return ""
    out = []
    for t, row in zip(timed, rows):
        s = "".join(str(x) for x in row) if isinstance(row, list) else str(row)
        s = s.strip()
        if not s or "歌词翻译由" in s or s.startswith("以下歌词翻译"):
            continue
        out.append("[" + lrc_stamp(t) + "]" + s)
    return "\n".join(out)


def main() -> int:
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    if not arg:
        return 1
    data = base64.b64decode(arg)
    if len(data) < 5:
        return 1
    # The magic is NOT encrypted: it is stripped, then the XOR starts at key[0].
    body = data[4:]
    plain = bytes(b ^ KEY[i % len(KEY)] for i, b in enumerate(body))
    try:
        text = zlib.decompress(plain)
    except zlib.error:
        text = plain
    out = text.decode("utf-8", "replace")
    trans = krc_translation(out)
    if trans:
        out += "\n[translation]\n" + trans
    sys.stdout.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
