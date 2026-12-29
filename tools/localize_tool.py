#!/usr/bin/env python3
"""Swift string-literal extraction and replacement helpers for zh-Hans work."""
from __future__ import annotations

import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Iterator


@dataclass
class Segment:
    kind: str  # text or expr
    value: str
    start: int
    end: int


@dataclass
class Literal:
    path: str
    start: int
    end: int
    content_start: int
    content_end: int
    quote: str
    content: str
    segments: list[Segment]

    def template(self) -> str:
        out = []
        idx = 0
        for seg in self.segments:
            if seg.kind == "text":
                out.append(seg.value)
            else:
                out.append("{" + str(idx) + "}")
                idx += 1
        return "".join(out)

    def expressions(self) -> list[str]:
        return [s.value for s in self.segments if s.kind == "expr"]


def _skip_swift_expression(s: str, i: int) -> int:
    """Given i just after '(' in \\(, return index just after matching ')'."""
    depth = 1
    n = len(s)
    in_string = False
    string_delim = ""
    while i < n and depth:
        c = s[i]
        if in_string:
            if c == "\\":
                i += 2
                continue
            if s.startswith(string_delim, i):
                in_string = False
                i += len(string_delim)
                continue
            i += 1
            continue
        if s.startswith('"""', i):
            in_string = True
            string_delim = '"""'
            i += 3
            continue
        if c == '"':
            in_string = True
            string_delim = '"'
            i += 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        i += 1
    return i


def parse_literals(source: str) -> Iterator[tuple[int, int, int, int, str, str]]:
    """Yield (literal_start, literal_end, content_start, content_end, quote, content)."""
    n = len(source)
    i = 0
    while i < n:
        # Comments: avoid treating quote inside comments as a literal.
        if source.startswith("//", i):
            j = source.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if source.startswith("/*", i):
            j = source.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if source.startswith('"""', i):
            cs = i + 3
            j = cs
            while j < n:
                if source[j] == "\\":
                    j += 2
                    continue
                if source.startswith('"""', j):
                    yield i, j + 3, cs, j, '"""', source[cs:j]
                    i = j + 3
                    break
                j += 1
            else:
                break
            continue
        if source[i] == '"':
            cs = i + 1
            j = cs
            while j < n:
                c = source[j]
                if c == "\\":
                    # Interpolation: preserve the whole \((...)) expression.
                    if j + 1 < n and source[j + 1] == "(":
                        j = _skip_swift_expression(source, j + 2)
                        continue
                    j += 2
                    continue
                if c == '"':
                    yield i, j + 1, cs, j, '"', source[cs:j]
                    i = j + 1
                    break
                if c == "\n":
                    # Invalid unterminated literal; stop scanning this line.
                    i = j + 1
                    break
                j += 1
            else:
                break
            continue
        i += 1


def split_segments(content: str) -> list[Segment]:
    segs: list[Segment] = []
    i = 0
    n = len(content)
    text_start = 0
    while i < n:
        if content[i] == "\\" and i + 1 < n and content[i + 1] == "(":
            if i > text_start:
                segs.append(Segment("text", content[text_start:i], text_start, i))
            end = _skip_swift_expression(content, i + 2)
            # end is after ')'
            segs.append(Segment("expr", content[i + 2 : end - 1], i, end))
            i = end
            text_start = i
            continue
        if content[i] == "\\":
            i += 2
        else:
            i += 1
    if text_start < n:
        segs.append(Segment("text", content[text_start:], text_start, n))
    return segs


def collect(root: str) -> list[dict]:
    rootp = Path(root)
    items: list[dict] = []
    for path in sorted(rootp.rglob("*.swift")):
        source = path.read_text()
        for ls, le, cs, ce, quote, content in parse_literals(source):
            segs = split_segments(content)
            template = "".join(
                seg.value if seg.kind == "text" else "{" + str(sum(1 for x in segs[:k] if x.kind == "expr")) + "}"
                for k, seg in enumerate(segs)
            )
            line = source.count("\n", 0, ls) + 1
            items.append(
                {
                    "path": str(path),
                    "line": line,
                    "start": ls,
                    "end": le,
                    "content_start": cs,
                    "content_end": ce,
                    "quote": quote,
                    "content": content,
                    "template": template,
                    "expressions": [s.value for s in segs if s.kind == "expr"],
                }
            )
    return items


def is_human_template(t: str) -> bool:
    if not re.search(r"[A-Za-z]", t):
        return False
    letters = len(re.findall(r"[A-Za-z]", t))
    if letters < 2:
        return False
    # Machine-only strings. Human sentences with dots/paths can still pass if
    # they contain spaces and enough letters; exact mapping controls replacement.
    if " " not in t and re.fullmatch(r"[A-Za-z0-9_./:?=&%{}()\[\],+~^$*|\\!#-]+", t):
        return False
    if re.search(r"https?://|^/|/[A-Za-z0-9_.-]+|\.(png|jpe?g|gif|dylib|bin|fd|img|qcow2|vmdk|zip|tar|gz|xz|tgz|json|plist|ipsw|deb|log|db|sqlite|wav|mp3|ttf|otf)$", t):
        # A few human sentences mention filenames; only skip when mostly path/url.
        stripped = re.sub(r"https?://\S+|[A-Za-z0-9_.-]+\.[A-Za-z0-9]{1,5}", "", t)
        if len(re.findall(r"[A-Za-z]", stripped)) < 8:
            return False
    return True


if __name__ == "__main__":
    cmd = sys.argv[1]
    root = sys.argv[2]
    out = sys.argv[3]
    items = collect(root)
    if cmd == "templates":
        counts: dict[str, int] = {}
        locs: dict[str, list[str]] = {}
        exprs: dict[str, list[str]] = {}
        for it in items:
            t = it["template"]
            if not is_human_template(t):
                continue
            counts[t] = counts.get(t, 0) + 1
            locs.setdefault(t, []).append(f'{it["path"]}:{it["line"]}')
            exprs[t] = it["expressions"]
        data = [
            {"template": t, "count": c, "expressions": exprs[t], "locations": locs[t][:4]}
            for t, c in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
        ]
        Path(out).write_text(json.dumps(data, ensure_ascii=False, indent=2))
        print(f"{len(data)} templates -> {out}")
    else:
        raise SystemExit(f"unknown command {cmd}")
