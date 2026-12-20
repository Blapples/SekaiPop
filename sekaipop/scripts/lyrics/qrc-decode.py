#!/usr/bin/env python3
"""QQ Music QRC -> KRC-shaped text for LyricsMath.krcToLrc.

QQ's lyric_download.fcg (lrctype=4) returns the karaoke file encrypted as hex:
3DES-ECB with QQ's own (non-standard) DES variant, then zlib. A key block rides
alongside it as plain LRC (contentts), and the romanisation comes back as the
same encrypted QRC again (contentroma).

Output: the word-timed rows in the KRC shape krcToLrc already reads
    [lineStart,lineDur]<offset,dur,0>text...
followed, when there is one, by "\n[translation]\n" and an ordinary LRC.
"""
import binascii
import json
import re
import sys
import zlib

QRC_KEY = b"!@#)(*$%123ZXC!@!@#)(NHL"

SBOX = [
    [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
    [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,15,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
    [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
    [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,10,13,8,9,4,5,11,12,7,2,14],
    [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
    [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
    [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
    [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11],
]

KEY_RND_SHIFT = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
KEY_PERM_C = [56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35]
KEY_PERM_D = [62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3]
KEY_COMPRESS = [13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1, 40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31]


def _bitnum(a, b, c):
    return ((a[(b // 32) * 4 + 3 - (b % 32) // 8] >> (7 - b % 8)) & 1) << c


def _bitnum_intr(a, b, c):
    return ((a >> (31 - b)) & 1) << c


def _bitnum_intl(a, b, c):
    return (((a & 0xFFFFFFFF) << b) & 0x80000000) >> c


def _sbox_bit(a):
    return (a & 32) | ((a & 31) >> 1) | ((a & 1) << 4)


def _initial_perm(inp):
    s0 = (_bitnum(inp, 57, 31) | _bitnum(inp, 49, 30) | _bitnum(inp, 41, 29) | _bitnum(inp, 33, 28)
          | _bitnum(inp, 25, 27) | _bitnum(inp, 17, 26) | _bitnum(inp, 9, 25) | _bitnum(inp, 1, 24)
          | _bitnum(inp, 59, 23) | _bitnum(inp, 51, 22) | _bitnum(inp, 43, 21) | _bitnum(inp, 35, 20)
          | _bitnum(inp, 27, 19) | _bitnum(inp, 19, 18) | _bitnum(inp, 11, 17) | _bitnum(inp, 3, 16)
          | _bitnum(inp, 61, 15) | _bitnum(inp, 53, 14) | _bitnum(inp, 45, 13) | _bitnum(inp, 37, 12)
          | _bitnum(inp, 29, 11) | _bitnum(inp, 21, 10) | _bitnum(inp, 13, 9) | _bitnum(inp, 5, 8)
          | _bitnum(inp, 63, 7) | _bitnum(inp, 55, 6) | _bitnum(inp, 47, 5) | _bitnum(inp, 39, 4)
          | _bitnum(inp, 31, 3) | _bitnum(inp, 23, 2) | _bitnum(inp, 15, 1) | _bitnum(inp, 7, 0))
    s1 = (_bitnum(inp, 56, 31) | _bitnum(inp, 48, 30) | _bitnum(inp, 40, 29) | _bitnum(inp, 32, 28)
          | _bitnum(inp, 24, 27) | _bitnum(inp, 16, 26) | _bitnum(inp, 8, 25) | _bitnum(inp, 0, 24)
          | _bitnum(inp, 58, 23) | _bitnum(inp, 50, 22) | _bitnum(inp, 42, 21) | _bitnum(inp, 34, 20)
          | _bitnum(inp, 26, 19) | _bitnum(inp, 18, 18) | _bitnum(inp, 10, 17) | _bitnum(inp, 2, 16)
          | _bitnum(inp, 60, 15) | _bitnum(inp, 52, 14) | _bitnum(inp, 44, 13) | _bitnum(inp, 36, 12)
          | _bitnum(inp, 28, 11) | _bitnum(inp, 20, 10) | _bitnum(inp, 12, 9) | _bitnum(inp, 4, 8)
          | _bitnum(inp, 62, 7) | _bitnum(inp, 54, 6) | _bitnum(inp, 46, 5) | _bitnum(inp, 38, 4)
          | _bitnum(inp, 30, 3) | _bitnum(inp, 22, 2) | _bitnum(inp, 14, 1) | _bitnum(inp, 6, 0))
    return s0, s1


def _inv_perm(s0, s1):
    d = [0] * 8
    d[3] = (_bitnum_intr(s1, 7, 7) | _bitnum_intr(s0, 7, 6) | _bitnum_intr(s1, 15, 5) | _bitnum_intr(s0, 15, 4) | _bitnum_intr(s1, 23, 3) | _bitnum_intr(s0, 23, 2) | _bitnum_intr(s1, 31, 1) | _bitnum_intr(s0, 31, 0)) & 255
    d[2] = (_bitnum_intr(s1, 6, 7) | _bitnum_intr(s0, 6, 6) | _bitnum_intr(s1, 14, 5) | _bitnum_intr(s0, 14, 4) | _bitnum_intr(s1, 22, 3) | _bitnum_intr(s0, 22, 2) | _bitnum_intr(s1, 30, 1) | _bitnum_intr(s0, 30, 0)) & 255
    d[1] = (_bitnum_intr(s1, 5, 7) | _bitnum_intr(s0, 5, 6) | _bitnum_intr(s1, 13, 5) | _bitnum_intr(s0, 13, 4) | _bitnum_intr(s1, 21, 3) | _bitnum_intr(s0, 21, 2) | _bitnum_intr(s1, 29, 1) | _bitnum_intr(s0, 29, 0)) & 255
    d[0] = (_bitnum_intr(s1, 4, 7) | _bitnum_intr(s0, 4, 6) | _bitnum_intr(s1, 12, 5) | _bitnum_intr(s0, 12, 4) | _bitnum_intr(s1, 20, 3) | _bitnum_intr(s0, 20, 2) | _bitnum_intr(s1, 28, 1) | _bitnum_intr(s0, 28, 0)) & 255
    d[7] = (_bitnum_intr(s1, 3, 7) | _bitnum_intr(s0, 3, 6) | _bitnum_intr(s1, 11, 5) | _bitnum_intr(s0, 11, 4) | _bitnum_intr(s1, 19, 3) | _bitnum_intr(s0, 19, 2) | _bitnum_intr(s1, 27, 1) | _bitnum_intr(s0, 27, 0)) & 255
    d[6] = (_bitnum_intr(s1, 2, 7) | _bitnum_intr(s0, 2, 6) | _bitnum_intr(s1, 10, 5) | _bitnum_intr(s0, 10, 4) | _bitnum_intr(s1, 18, 3) | _bitnum_intr(s0, 18, 2) | _bitnum_intr(s1, 26, 1) | _bitnum_intr(s0, 26, 0)) & 255
    d[5] = (_bitnum_intr(s1, 1, 7) | _bitnum_intr(s0, 1, 6) | _bitnum_intr(s1, 9, 5) | _bitnum_intr(s0, 9, 4) | _bitnum_intr(s1, 17, 3) | _bitnum_intr(s0, 17, 2) | _bitnum_intr(s1, 25, 1) | _bitnum_intr(s0, 25, 0)) & 255
    d[4] = (_bitnum_intr(s1, 0, 7) | _bitnum_intr(s0, 0, 6) | _bitnum_intr(s1, 8, 5) | _bitnum_intr(s0, 8, 4) | _bitnum_intr(s1, 16, 3) | _bitnum_intr(s0, 16, 2) | _bitnum_intr(s1, 24, 1) | _bitnum_intr(s0, 24, 0)) & 255
    return d


def _des_f(state, key):
    t1 = (_bitnum_intl(state, 31, 0) | ((state & 0xF0000000) >> 1) | _bitnum_intl(state, 4, 5)
          | _bitnum_intl(state, 3, 6) | ((state & 0x0F000000) >> 3) | _bitnum_intl(state, 8, 11)
          | _bitnum_intl(state, 7, 12) | ((state & 0x00F00000) >> 5) | _bitnum_intl(state, 12, 17)
          | _bitnum_intl(state, 11, 18) | ((state & 0x000F0000) >> 7) | _bitnum_intl(state, 16, 23))
    t2 = (_bitnum_intl(state, 15, 0) | ((state & 0x0000F000) << 15) | _bitnum_intl(state, 20, 5)
          | _bitnum_intl(state, 19, 6) | ((state & 0x00000F00) << 13) | _bitnum_intl(state, 24, 11)
          | _bitnum_intl(state, 23, 12) | ((state & 0x000000F0) << 11) | _bitnum_intl(state, 28, 17)
          | _bitnum_intl(state, 27, 18) | ((state & 0x0000000F) << 9) | _bitnum_intl(state, 0, 23))
    lrg = [((t1 >> 24) & 0xFF) ^ key[0], ((t1 >> 16) & 0xFF) ^ key[1], ((t1 >> 8) & 0xFF) ^ key[2],
           ((t2 >> 24) & 0xFF) ^ key[3], ((t2 >> 16) & 0xFF) ^ key[4], ((t2 >> 8) & 0xFF) ^ key[5]]
    state = ((SBOX[0][_sbox_bit(lrg[0] >> 2)] << 28)
             | (SBOX[1][_sbox_bit(((lrg[0] & 0x03) << 4) | (lrg[1] >> 4))] << 24)
             | (SBOX[2][_sbox_bit(((lrg[1] & 0x0F) << 2) | (lrg[2] >> 6))] << 20)
             | (SBOX[3][_sbox_bit(lrg[2] & 0x3F)] << 16)
             | (SBOX[4][_sbox_bit(lrg[3] >> 2)] << 12)
             | (SBOX[5][_sbox_bit(((lrg[3] & 0x03) << 4) | (lrg[4] >> 4))] << 8)
             | (SBOX[6][_sbox_bit(((lrg[4] & 0x0F) << 2) | (lrg[5] >> 6))] << 4)
             | SBOX[7][_sbox_bit(lrg[5] & 0x3F)])
    return (_bitnum_intl(state, 15, 0) | _bitnum_intl(state, 6, 1) | _bitnum_intl(state, 19, 2)
            | _bitnum_intl(state, 20, 3) | _bitnum_intl(state, 28, 4) | _bitnum_intl(state, 11, 5)
            | _bitnum_intl(state, 27, 6) | _bitnum_intl(state, 16, 7) | _bitnum_intl(state, 0, 8)
            | _bitnum_intl(state, 14, 9) | _bitnum_intl(state, 22, 10) | _bitnum_intl(state, 25, 11)
            | _bitnum_intl(state, 4, 12) | _bitnum_intl(state, 17, 13) | _bitnum_intl(state, 30, 14)
            | _bitnum_intl(state, 9, 15) | _bitnum_intl(state, 1, 16) | _bitnum_intl(state, 7, 17)
            | _bitnum_intl(state, 23, 18) | _bitnum_intl(state, 13, 19) | _bitnum_intl(state, 31, 20)
            | _bitnum_intl(state, 26, 21) | _bitnum_intl(state, 2, 22) | _bitnum_intl(state, 8, 23)
            | _bitnum_intl(state, 18, 24) | _bitnum_intl(state, 12, 25) | _bitnum_intl(state, 29, 26)
            | _bitnum_intl(state, 5, 27) | _bitnum_intl(state, 21, 28) | _bitnum_intl(state, 10, 29)
            | _bitnum_intl(state, 3, 30) | _bitnum_intl(state, 24, 31))


def _des_crypt(inp, key):
    s0, s1 = _initial_perm(inp)
    for idx in range(15):
        prev = s1
        s1 = _des_f(s1, key[idx]) ^ s0
        s0 = prev
    s0 = _des_f(s1, key[15]) ^ s0
    return _inv_perm(s0, s1)


def _key_schedule(key, decrypt):
    sched = [[0] * 6 for _ in range(16)]
    c = 0
    for i in range(28):
        c |= _bitnum(key, KEY_PERM_C[i], 31 - i)
    d = 0
    for i in range(28):
        d |= _bitnum(key, KEY_PERM_D[i], 31 - i)
    for i in range(16):
        c = ((c << KEY_RND_SHIFT[i]) | (c >> (28 - KEY_RND_SHIFT[i]))) & 0xFFFFFFF0
        d = ((d << KEY_RND_SHIFT[i]) | (d >> (28 - KEY_RND_SHIFT[i]))) & 0xFFFFFFF0
        togen = 15 - i if decrypt else i
        for j in range(24):
            sched[togen][j // 8] |= _bitnum_intr(c, KEY_COMPRESS[j], 7 - (j % 8))
        for j in range(24, 48):
            sched[togen][j // 8] |= _bitnum_intr(d, KEY_COMPRESS[j] - 27, 7 - (j % 8))
    return sched


def _triple_des_ecb_decrypt(data, key):
    ks = [_key_schedule(key[16:24], True), _key_schedule(key[8:16], False), _key_schedule(key[0:8], True)]
    out = bytearray()
    for off in range(0, len(data) // 8 * 8, 8):
        block = list(data[off:off + 8])
        for i in range(3):
            block = _des_crypt(block, ks[i])
        out.extend(block)
    out.extend(data[len(data) // 8 * 8:])
    return bytes(out)


def _inflate(data):
    for skip in range(0, 9):
        for wbits in (zlib.MAX_WBITS, -zlib.MAX_WBITS):
            try:
                return zlib.decompress(data[skip:], wbits)
            except Exception:
                pass
    return None


def decrypt_qrc(text):
    s = (text or "").strip()
    if not s:
        return None
    if s.startswith("<"):
        return s
    try:
        raw = binascii.unhexlify(s)
    except Exception:
        return None
    out = _inflate(_triple_des_ecb_decrypt(raw, QRC_KEY))
    return out.decode("utf-8", "replace") if out is not None else None


def _attrs(body):
    out = {}
    for m in re.finditer(r'([A-Za-z0-9_]+)\s*=\s*"([^"]*)"', body, re.S):
        out[m.group(1)] = _xml_unescape(m.group(2))
    return out


def _xml_unescape(s):
    s = s.replace("&quot;", '"').replace("&apos;", "'").replace("&lt;", "<").replace("&gt;", ">")
    s = re.sub(r"&#x([0-9a-fA-F]+);", lambda m: chr(int(m.group(1), 16)), s)
    s = re.sub(r"&#(\d+);", lambda m: chr(int(m.group(1))), s)
    return s.replace("&amp;", "&")


def lyric_contents(xml):
    """Each Lyric_1 element's LyricContent attribute, raw newlines kept.

    QRC does not escape double quotes inside LyricContent, so a quote-to-quote scan stops at the
    first quoted phrase in a lyric (the file played to 60 s and stopped there). The attribute is
    the last one on the element: take everything up to the quote that is followed by /> or >.
    """
    out = []
    i = 0
    name = "Lyric_1"
    while True:
        j = xml.find("<" + name, i)
        if j < 0:
            break
        k = j + 1 + len(name)
        if k < len(xml) and xml[k] not in " \t\r\n/>":
            i = k
            continue
        key = 'LyricContent="'
        a = xml.find(key, k)
        if a < 0:
            i = k
            continue
        v = a + len(key)
        q = v
        while True:
            q = xml.find('"', q)
            if q < 0:
                break
            rest = xml[q + 1:].lstrip()
            if rest.startswith("/>") or rest.startswith(">"):
                out.append(xml[v:q])
                break
            q += 1
        i = (q + 1) if q >= 0 else k
    return out


def parse_qrc_content(content):
    """[lineStart,lineDur]text(start,dur)text(start,dur)... -> rows."""
    rows = []
    for raw in content.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        line = raw.rstrip(" \t")
        m = re.match(r"^\[(\d+),(\d+)\](.*)$", line)
        if not m:
            continue
        start = int(m.group(1))
        dur = int(m.group(2))
        rest = m.group(3)
        words = []
        pos = 0
        for tm in re.finditer(r"\((\d+),(\d+)(?:,\d+)?\)", rest):
            words.append((int(tm.group(1)), int(tm.group(2)), rest[pos:tm.start()]))
            pos = tm.end()
        if pos < len(rest):
            if words:
                t, d, txt = words[-1]
                words[-1] = (t, d, txt + rest[pos:])
            else:
                words.append((start, 0, rest[pos:]))
        rows.append((start, dur, words))
    return rows


ROLE_WORDS = {"男", "女", "合", "合唱", "对唱", "伴唱", "和声", "男声", "女声", "男女", "全员", "齐唱"}
BOTH_ROLES = {"合", "合唱", "男女", "全员", "齐唱"}
CREDIT_PREFIX = re.compile(
    r"^(?:作词|作詞|作曲|编曲|編曲|词|詞|曲|制作人|製作人|监制|監製|混音|母带|母帶|录音|錄音|"
    r"吉他|贝斯|鼓|键盘|鍵盤|和声|和聲|合声|合聲|配唱|统筹|統籌|企划|企劃|出品|发行|發行|"
    r"原唱|演唱|歌手|音乐|音樂|制作|製作|录音师|錄音師|混音师|混音師|母带师|母帶師|"
    r"词曲|词作者|曲作者|编曲人|制作人producer|op|sp)\s*$", re.I)


def _is_credit_label(label):
    return bool(CREDIT_PREFIX.match(label.strip()))


def _is_role_label(label, standalone, known):
    lbl = label.strip()
    if not lbl or _is_credit_label(lbl):
        return False
    if lbl in ROLE_WORDS or lbl in known:
        return True
    if standalone:
        return True
    # Inline duet labels are singer names (Jay, aMEI, BY2, Yumi) or a one-character
    # surname/nickname (汪) on such songs.
    if re.fullmatch(r"[A-Za-z][A-Za-z0-9 .&'_-]{0,14}", lbl):
        return True
    if len(lbl) == 1 and ord(lbl) > 0x2e7f:
        return True
    return False


def _trim_words(words, n):
    out = []
    rem = n
    for t, d, text in words:
        if rem > 0:
            if len(text) <= rem:
                rem -= len(text)
                continue
            text = text[rem:]
            rem = 0
        out.append((t, d, text))
    return out


def adapt_roles(rows):
    """QRC has no role attribute: a duet is written as separate rows or prefixes like
    '男：' / '女：' / '合：' / 'Jay：' / 'aMEI：'. Drop the label, carry it to the lines that
    follow, and flag the other singer's lines so the widget tints the two sides apart."""
    texts = ["".join((w[2] or "") for w in words).strip() for _, _, words in rows]
    known = set()
    for text in texts:
        m = re.match(r"^([^\s:：]{1,12})\s*[:：]\s*$", text)
        if m and not _is_credit_label(m.group(1)):
            known.add(m.group(1).strip())
    out = []
    current = None
    first = None
    for (start, dur, words), text in zip(rows, texts):
        if text == "":
            continue
        m = re.match(r"^\s*([^\s:：]{1,12})\s*[:：]\s*(.*)$", text)
        if m:
            label = m.group(1).strip()
            rest = m.group(2)
            if _is_role_label(label, rest.strip() == "", known):
                current = label
                if rest.strip() == "":
                    continue
                words = _trim_words(words, m.start(2))
                if "".join((w[2] or "") for w in words).strip() == "":
                    continue
        opp = False
        if current is not None and current not in BOTH_ROLES:
            if first is None:
                first = current
            opp = current != first
        out.append((opp, start, dur, words))
    return out


def krc_shaped(rows):
    out = []
    for row in rows:
        if len(row) == 4:
            opp, start, dur, words = row
        else:
            opp, (start, dur, words) = False, row
        parts = []
        for t, d, text in words:
            text = (text or "").replace("\n", " ").replace("\r", " ")
            if text == "":
                continue
            off = max(0, t - start)
            parts.append("<%d,%d,0>%s" % (off, max(0, d), text))
        if parts:
            out.append(("[opp]" if opp else "") + "[%d,%d]%s" % (start, dur, "".join(parts)))
    return "\n".join(out)


def qrc_lines_lrc(rows):
    out = []
    for start, dur, words in rows:
        text = "".join((w[2] or "") for w in words).strip()
        if text == "":
            continue
        ms = max(0, int(start))
        out.append("[%02d:%02d.%03d]%s" % (ms // 60000, (ms % 60000) // 1000, ms % 1000, text))
    return out


def plain_ts_lines(text):
    out = []
    for ln in (text or "").replace("\r\n", "\n").split("\n"):
        m = re.match(r"^\s*\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]\s*(.*)$", ln)
        if not m:
            continue
        body = m.group(4).strip()
        if body == "" or body == "//" or body == "／":
            continue
        out.append(ln.strip())
    return out


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        payload = json.loads(arg) if arg else {}
    except Exception:
        return 1
    xml = decrypt_qrc(payload.get("content", ""))
    if not xml:
        return 1
    contents = lyric_contents(xml)
    if not contents:
        return 1
    rows = adapt_roles(parse_qrc_content(contents[0]))
    body = krc_shaped(rows)
    if not body:
        return 1
    trans = plain_ts_lines(payload.get("ts", ""))
    if not trans:
        rx = decrypt_qrc(payload.get("roma", ""))
        if rx:
            rc = lyric_contents(rx)
            if rc:
                trans = qrc_lines_lrc(parse_qrc_content(rc[0]))
    out = body
    if trans:
        out += "\n[translation]\n" + "\n".join(trans)
    sys.stdout.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
