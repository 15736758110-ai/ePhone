#!/usr/bin/env python3
"""Batch-translate extracted Swift UI templates with GitHub Models."""
from __future__ import annotations

import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from localize_tool import collect, is_human_template  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "translations.auto.json"
REPORT = ROOT / "translation-report.json"
ENDPOINT = "https://models.github.ai/inference/chat/completions"
MODEL = os.environ.get("TRANSLATE_MODEL", "openai/gpt-4.1-mini")
BATCH_SIZE = int(os.environ.get("BATCH_SIZE", "20"))

PROTECT_RULES = [
    (re.compile(r"https?://[^\s\"'）)]+"), "URL"),
    (re.compile(r"\b[A-Za-z0-9_.-]+\.(?:qcow2|img|raw|vhd|vhdx|vmdk|iso|zip|xz|gz|tar|json|plist|bin|fd|dylib|app|ipsw|deb|md5|sha256|txt|rom|dtb|dmg|log|db|sqlite)\b"), "FILE"),
    (re.compile(r"/[A-Za-z0-9_./-]+"), "PATH"),
]


def protect(text: str) -> tuple[str, dict[str, str]]:
    mapping: dict[str, str] = {}
    out = text
    # Placeholders first. Use tokens that survive translation clearly.
    for i in sorted({int(x) for x in re.findall(r"\{(\d+)\}", text)}):
        token = f" ZXPH{i}XZ "
        mapping[token.strip()] = "{" + str(i) + "}"
        out = out.replace("{" + str(i) + "}", token)
    for rx, kind in PROTECT_RULES:
        def repl(m: re.Match) -> str:
            key = f" ZX{kind}{len(mapping)}XZ "
            mapping[key.strip()] = m.group(0)
            return key
        out = rx.sub(repl, out)
    return out, mapping


def restore(text: str, mapping: dict[str, str]) -> str:
    # Model may remove spaces around tokens; normalize token spellings loosely.
    for token, original in mapping.items():
        text = text.replace(token, original)
        loose = token.replace(" ", "")
        text = re.sub(re.escape(loose), original, text, flags=re.I)
    return text.strip()


def call_model(items: list[dict], token: str) -> list[dict]:
    numbered = []
    protected_maps = {}
    for it in items:
        p, m = protect(it["template"])
        protected_maps[it["id"]] = m
        numbered.append({"id": it["id"], "en": p})
    system = (
        "你是资深 iOS 本地化译者，负责把 ePhone 模拟器 App 的英文界面翻译成自然、简洁的简体中文。"
        "必须覆盖按钮、标题、设置项、说明、弹窗、错误提示和进度文本。"
        "严格保留所有占位符（如 {0}、%@、%d、%.1f）、换行转义 \\n、URL、路径、文件名、"
        "哈希值、QEMU/内核参数、版本号、机型代号、品牌名和系统名；这些内容不要翻译。"
        "iPhone、iPad、iOS、QEMU、UEFI、GSI、IPSW、JIT、SHA-256、MD5、LineageOS、Android 等通用专有名词保留原文。"
        "若整条只是代码、命令、参数、文件名、URL、机型/芯片/版本号，则原样返回。"
        "不要解释，不要增删占位符，不要输出 Markdown。"
        '只输出 JSON：{"items":[{"id":1,"zh":"译文"}]}。'
    )
    body = json.dumps(
        {
            "model": MODEL,
            "temperature": 0,
            "max_tokens": 16000,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": json.dumps({"items": numbered}, ensure_ascii=False)},
            ],
        },
        ensure_ascii=False,
    ).encode("utf-8")
    req = urllib.request.Request(
        ENDPOINT,
        data=body,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Accept": "application/json",
            "X-GitHub-Api-Version": "2022-11-28",
        },
        method="POST",
    )
    last = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                raw = r.read().decode("utf-8")
            data = json.loads(raw)
            content = data["choices"][0]["message"]["content"]
            content = re.sub(r"^```(?:json)?\s*|\s*```$", "", content.strip(), flags=re.M)
            parsed = json.loads(content)
            rows = parsed.get("items", parsed if isinstance(parsed, list) else [])
            by_id = {int(x["id"]): x.get("zh", "") for x in rows if "id" in x}
            result = []
            for it in items:
                zh = by_id.get(it["id"], "")
                if not zh:
                    raise ValueError(f"missing id {it['id']}")
                zh = restore(str(zh), protected_maps[it["id"]])
                result.append({"id": it["id"], "template": it["template"], "zh": zh})
            return result
        except (urllib.error.HTTPError, urllib.error.URLError, KeyError, ValueError, json.JSONDecodeError) as e:
            last = e
            detail = ""
            if isinstance(e, urllib.error.HTTPError):
                detail = e.read().decode("utf-8", "ignore")[:1000]
            print(f"batch attempt {attempt + 1} failed: {type(e).__name__}: {e} {detail}", file=sys.stderr)
            time.sleep(3 * (attempt + 1))
    raise RuntimeError(f"model batch failed: {last}")


def valid(en: str, zh: str) -> tuple[bool, str]:
    if not zh:
        return False, "empty"
    for pat in [r"\{\d+\}", r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[a-zA-Z@]", r"\\n"]:
        a = sorted(re.findall(pat, en))
        b = sorted(re.findall(pat, zh))
        if a != b:
            return False, f"placeholder mismatch {pat}: {a} != {b}"
    return True, ""


def main() -> None:
    token = os.environ.get("GITHUB_TOKEN")
    if not token:
        raise SystemExit("GITHUB_TOKEN is required")
    occurrences = collect(str(ROOT / "ePhone"))
    counts: dict[str, int] = {}
    for occ in occurrences:
        t = occ["template"]
        if is_human_template(t):
            counts[t] = counts.get(t, 0) + 1
    templates = sorted(counts)
    items = [{"id": i + 1, "template": t, "count": counts[t]} for i, t in enumerate(templates)]
    translations: dict[str, str] = {}
    if OUT.exists():
        for row in json.loads(OUT.read_text()):
            translations[row["template"]] = row["zh"]
    todo = [x for x in items if x["template"] not in translations]
    print(f"templates={len(items)} cached={len(translations)} todo={len(todo)}")
    failures = []
    for start in range(0, len(todo), BATCH_SIZE):
        batch = todo[start : start + BATCH_SIZE]
        print(f"translating {start + 1}-{start + len(batch)} / {len(todo)}")
        rows = call_model(batch, token)
        for row in rows:
            ok, reason = valid(row["template"], row["zh"])
            if ok:
                translations[row["template"]] = row["zh"]
            else:
                failures.append({**row, "reason": reason})
                print(f"invalid {row['id']}: {reason}", file=sys.stderr)
        OUT.write_text(
            json.dumps(
                [{"template": k, "zh": v} for k, v in sorted(translations.items())],
                ensure_ascii=False,
                indent=2,
            )
        )
        time.sleep(0.5)
    REPORT.write_text(json.dumps({"failures": failures}, ensure_ascii=False, indent=2))
    print(f"saved {len(translations)} translations; failures={len(failures)}")
    if failures:
        raise SystemExit(2)


if __name__ == "__main__":
    main()
