#!/usr/bin/env python3
"""Segment a whole track once; cache text boundaries, never guessed audio timing."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import unicodedata

VERSION = "dictionary-v1"
HAN = re.compile(r"[\u3400-\u9fff]")
KANA = re.compile(r"[\u3040-\u30ff\uff66-\uff9f]")
BLOCKS = re.compile(r"\s+|[()（）]|[^\s()（）]+")


def segment(text, chinese, japanese):
    result = []
    gap = False
    adlib = False
    for match in BLOCKS.finditer(text):
        chunk = match.group()
        if chunk.isspace():
            gap = bool(result)
            continue
        if chunk in "(（":
            adlib = True
            continue
        if chunk in ")）":
            adlib = False
            continue
        if KANA.search(text):
            japanese.setText(chunk)
            start = 0
            # ICU offsets are UTF-16, Python indexes are Unicode code points.
            encoded = chunk.encode("utf-16-le")
            pieces = []
            for end in japanese:
                pieces.append(encoded[start * 2:end * 2].decode("utf-16-le"))
                start = end
        elif HAN.search(chunk):
            pieces = chinese.cut(chunk, HMM=True)
        else:
            pieces = [chunk]
        for piece in pieces:
            if not piece:
                continue
            punctuation = all(unicodedata.category(c).startswith("P") for c in piece)
            if punctuation and result and bool(result[-1].get("adlib")) == adlib and not gap:
                result[-1]["s"] += piece
                continue
            token = {"s": piece, "gap": gap}
            if adlib:
                token["adlib"] = True
            result.append(token)
            gap = False
    return result


def main():
    texts = json.loads(sys.argv[1])
    key = hashlib.sha256((VERSION + json.dumps(texts, ensure_ascii=False)).encode()).hexdigest()
    cache = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "sekaipop/lyric-segments"
    target = cache / (key + ".json")
    try:
        data = json.loads(target.read_text())
        if isinstance(data, list) and len(data) == len(texts):
            print(json.dumps(data, ensure_ascii=False))
            return
    except (OSError, ValueError):
        pass
    import jieba
    import icu
    jieba.setLogLevel(50)
    japanese = icu.BreakIterator.createWordInstance(icu.Locale("ja"))
    data = [segment(text, jieba, japanese) for text in texts]
    output = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    try:
        cache.mkdir(parents=True, exist_ok=True)
        temporary = target.with_suffix("." + str(os.getpid()) + ".tmp")
        temporary.write_text(output)
        temporary.replace(target)
    except OSError:
        pass
    print(output)


if __name__ == "__main__":
    main()
