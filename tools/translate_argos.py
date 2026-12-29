#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

import torch

# Argos's old Stanza checkpoints predate PyTorch 2.6's safer default.
_orig_torch_load = torch.load
torch.load = lambda *args, **kwargs: _orig_torch_load(*args, **{**kwargs, "weights_only": False})

from argostranslate.translate import translate  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from localize_tool import is_human_template  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / "templates.json"
OUT = ROOT / "translations.auto.json"
REPORT = ROOT / "translation-report.json"

TOKEN_RE = re.compile(
    r"(\{\d+\}"
    r"|%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[a-zA-Z@]"
    r"|https?://\S+"
    r"|\\n"
    r"|\n"
    r"|/[A-Za-z0-9_./-]+"
    r"|[A-Za-z0-9_.-]+\.(?:qcow2|img|iso|ips|dylib|fd|rom|bin|json|plist|pkg|ipa|zip|tar|gz|sh|txt|db|sqlite)"
    r"|(?<![A-Za-z0-9])(?:GB|MB|KB|TB|GiB|MiB|KiB|TiB|MHz|GHz|CPU|GPU|RAM|ROM|BIOS|UEFI|JIT|UDID|UUID|ECID|IPA|QEMU|QCOW2|URL|URI|API|ADB|VNC|ID)(?![A-Za-z0-9]))"
)
CODE_RE = re.compile(
    r"(#include|using namespace|struct \w+|float4|console=tty|default_boot_device=|"
    r"root=/dev/|ohos\.[a-z_]+=|virtio_mmio|androidboot\.|[A-Za-z0-9_.-]+=[^ ]*,[A-Za-z0-9_.-]+=)"
)

GLOSSARY = [
    ("系统图像", "系统镜像"),
    ("系统映像", "系统镜像"),
    ("停电", "关机"),
    ("关掉电源", "关机"),
    ("电话", "手机"),
    ("智能手机", "手机"),
    ("仿真器", "模拟器"),
    ("模拟机", "模拟器"),
    ("固件文件", "固件文件"),
    ("签名配置文件", "签名描述文件"),
    ("配置文件", "描述文件"),
    ("预设计", "预设"),
    ("预置", "预设"),
    ("侧载", "侧载"),
    ("旁路加载", "侧载"),
    ("重新签名", "重签"),
    ("校验和", "校验值"),
    ("散列值", "哈希值"),
    ("检查总和", "校验值"),
    ("数据盘", "数据磁盘"),
    ("根盘", "根磁盘"),
    ("主盘", "主磁盘"),
    ("虚拟盘", "虚拟磁盘"),
    ("启动磁盘", "启动磁盘"),
    ("引导磁盘", "启动磁盘"),
    ("内存余量", "可用内存上限"),
    ("记忆体", "内存"),
]

# Order matters: phrase corrections after generic MT.
PHRASE_FIX = [
    ("先关机，然后添加系统镜像", "请先关机，再添加系统镜像。"),
    ("加入系统镜像", "添加系统镜像"),
    ("添加系统图像", "添加系统镜像"),
]


def protect(text: str) -> tuple[str, list[str]]:
    saved: list[str] = []

    def repl(m: re.Match) -> str:
        idx = len(saved)
        saved.append(m.group(0))
        return f" ZXPH{idx}XZ "

    protected = TOKEN_RE.sub(repl, text)
    return protected, saved


def restore(text: str, saved: list[str]) -> str:
    # Remove spaces inserted around protected marks, then restore in order.
    for i, original in enumerate(saved):
        mark = f"ZXPH{i}XZ"
        text = re.sub(r"\s*" + mark + r"\s*", lambda m: original, text, flags=re.I)
    return text.strip()


def post_edit(en: str, zh: str) -> str:
    zh = zh.replace("？", "?").replace("！", "!") if False else zh
    for a, b in GLOSSARY:
        zh = zh.replace(a, b)
    for a, b in PHRASE_FIX:
        zh = zh.replace(a, b)
    # Keep common technical spacing readable without touching placeholders.
    zh = re.sub(r"[ \t]{2,}", " ", zh)
    zh = re.sub(r"\s+([，。；：、）】])", r"\1", zh)
    zh = re.sub(r"([（【])\s+", r"\1", zh)
    return zh.strip()


def valid(en: str, zh: str) -> tuple[bool, str]:
    if not zh:
        return False, "empty"
    checks = [r"\{\d+\}", r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[a-zA-Z@]", r"\\n"]
    for pat in checks:
        a = sorted(re.findall(pat, en))
        b = sorted(re.findall(pat, zh))
        if a != b:
            return False, f"placeholder mismatch {pat}: {a} != {b}"
    # Reject catastrophic token repetition/hallucination.
    if len(zh) > max(1200, len(en) * 5):
        return False, "translation too long"
    if re.search(r"(.)\1{40,}", zh):
        return False, "repeated characters"
    return True, ""


def should_translate(en: str) -> bool:
    if not is_human_template(en):
        return False
    if CODE_RE.search(en):
        return False
    # Pure version/model/path strings are safe to leave untouched.
    words = re.findall(r"[A-Za-z]{2,}", en)
    if not words:
        return False
    if len(words) <= 2 and not re.search(r"\s", en.strip()):
        return False
    return True


def main() -> None:
    items = json.loads(TEMPLATES.read_text())
    result: dict[str, str] = {}
    failures = []
    skipped = []
    if OUT.exists():
        for row in json.loads(OUT.read_text()):
            result[row["template"]] = row["zh"]
    todo = [x["template"] for x in items if x["template"] not in result]
    print(f"templates={len(items)} cached={len(result)} todo={len(todo)}", flush=True)
    for n, en in enumerate(todo, 1):
        if not should_translate(en):
            result[en] = en
            skipped.append(en)
            continue
        protected, saved = protect(en)
        try:
            zh_raw = translate(protected, "en", "zh")
            zh = restore(zh_raw, saved)
            zh = post_edit(en, zh)
            ok, reason = valid(en, zh)
            if not ok:
                failures.append({"template": en, "zh": zh, "reason": reason})
                # Keep English as a safe fallback; report for manual review.
                zh = en
            result[en] = zh
        except Exception as e:
            failures.append({"template": en, "zh": "", "reason": f"{type(e).__name__}: {e}"})
            result[en] = en
        if n % 50 == 0:
            print(f"{n}/{len(todo)} failures={len(failures)}", flush=True)
            OUT.write_text(json.dumps([{"template": k, "zh": v} for k, v in result.items()], ensure_ascii=False, indent=2))
    OUT.write_text(json.dumps([{"template": k, "zh": v} for k, v in result.items()], ensure_ascii=False, indent=2))
    REPORT.write_text(json.dumps({"failures": failures, "skipped_count": len(skipped)}, ensure_ascii=False, indent=2))
    print(f"done failures={len(failures)} skipped={len(skipped)}", flush=True)
    if failures:
        print("first failures:")
        for f in failures[:10]:
            print("-", f["reason"], f["template"][:100], "=>", f.get("zh", "")[:100])


if __name__ == "__main__":
    main()
