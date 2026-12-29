#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from localize_tool import collect, split_segments  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
MAP_DIR = ROOT / "translations"
AUTO_MAP = ROOT / "translations.auto.json"
MANUAL_MAP = ROOT / "translations.manual.json"
TEMPLATE_FILE = ROOT / "templates.json"

RISKY_LINE = re.compile(
    r"(UserDefaults|forKey:|CodingKeys|rawValue|URL\(string:|appendPathComponent|"
    r"NSLocalizedString|CFBundle|registerDefaults|setObject:|object\(forKey:|"
    r"NSNotification\.Name|Notification\.Name|NotificationCenter|"
    r"\.documentDirectory|appendingPathComponent|UIPasteboard|pasteboard|"
    r"JSONDecoder|JSONEncoder|decode\(|encode\(|FileManager|Timer\.|timer|"
    r"UserDefaults\.standard)"
)


def swift_escape_text(text: str) -> str:
    # Preserve existing Swift escape sequences. Escape unescaped double quotes.
    out = []
    i = 0
    while i < len(text):
        c = text[i]
        if c == "\\" and i + 1 < len(text):
            out.append(c)
            out.append(text[i + 1])
            i += 2
            continue
        if c == '"':
            out.append('\\"')
        else:
            out.append(c)
        i += 1
    return "".join(out)


def render(template_zh: str, expressions: list[str], multiline: bool = False) -> str:
    parts = re.split(r"\{(\d+)\}", template_zh)
    # parts: text, index, text, index, text...
    out = []
    expr_i = 0
    for i, part in enumerate(parts):
        if i % 2 == 0:
            escaped = swift_escape_text(part)
            if not multiline:
                escaped = escaped.replace("\r\n", "\\n").replace("\n", "\\n").replace("\r", "\\n")
            out.append(escaped)
        else:
            idx = int(part)
            if idx >= len(expressions):
                raise ValueError(f"missing expression {idx}")
            out.append("\\(" + expressions[idx] + ")")
            expr_i += 1
    # Chinese templates may intentionally omit English plural-suffix expressions.
    return "".join(out)


def load_map() -> dict[str, str]:
    mapping: dict[str, str] = {}
    if not MAP_DIR.exists():
        return mapping
    for path in sorted(MAP_DIR.glob("*.tsv")):
        for lineno, line in enumerate(path.read_text().splitlines(), 1):
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            if "|||" not in line:
                raise ValueError(f"{path}:{lineno} expected id|||text")
            sid, zh = line.split("|||", 1)
            sid = sid.strip()
            if not sid.isdigit():
                raise ValueError(f"{path}:{lineno} bad id {sid}")
            mapping[sid] = zh.strip()
    return mapping


def placeholder_problems(en: str, zh: str) -> list[str]:
    problems = []
    patterns = [
        r"\{\d+\}",
        r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[a-zA-Z@]",
        r"\\n",
    ]
    for pat in patterns:
        a = sorted(re.findall(pat, en))
        b = sorted(re.findall(pat, zh))
        if a != b:
            problems.append(f"{pat}: {a} != {b}")
    return problems


POLISH_RULES = [
    (r"互联网档案馆的存檔,存档日期\d{4}-\d{2}-\d{2}\.?", "互联网档案馆"),
    (r"[（(]原始内容存档于[^）)]*[）)]", ""),
    (r"维基百科中的相关条目.*$", ""),
    (r"\s*[（(](?:英语|日语|韩语|简体中文|中文(?:\(简体\))?|法语|德语|西班牙语|俄语)[.)]?[）)]", ""),
    (r"\s*请检查(?:url|isbn)=值\s*\(帮助\)\.?", ""),
    (r"\s*[（(]英语\s*[:：][^）)]*[）)]", ""),
    ("靴子菜单", "启动菜单"),
    ("靴子", "启动"),
    ("JIT关机", "JIT 关闭"),
    ("捆绑船", "安装包内置"),
    ("星洲网", ""),
    ("小美", "小米"),
    ("建築", "构建"),
    ("建置", "构建"),
    ("单塔p", "一键"),
    ("乌邦图触摸", "Ubuntu Touch"),
    ("视窗手机", "Windows Phone"),
    ("窗口手机", "Windows Phone"),
    ("网络OS", "webOS"),
    ("个人计算机", "PC"),
    ("只有设备", "仅设备"),
    ("无图像", "无镜像"),
    ("带上你自己的", "自备文件"),
    ("一个窃听装置", "一键配置"),
    ("一个窃听器设置", "一键配置"),
    ("一个窃听设置", "一键配置"),
    ("窃听装置", "一键配置"),
    ("第14条", "XOS 14"),
    ("第一只靴子", "首次启动"),
    ("布特", "启动"),
    ("拍拍Boot的镜头", "点击“启动”"),
    ("拍拍Boot", "点击“启动”"),
    ("关上这个屏幕", "关闭本页面"),
    ("苹果公司的固件服务器答错", "Apple 固件服务器返回错误"),
    ("踢踏靴", "点击“启动”"),
    ("踢踏", "点击"),
    ("一个水龙头预设", "一键预设"),
    ("一个水龙头", "一次点击"),
    ("水龙头预设", "一键预设"),
    ("水龙头", "点击"),
    ("一塔普", "一键"),
    ("单塔普", "一键"),
    ("单调", "一键"),
    ("瓷砖", "卡片"),
    ("瓦片", "卡片"),
    ("牌片", "卡片"),
    ("瓦子", "卡片"),
    ("本建筑", "此构建"),
    ("这个建筑", "此构建"),
    ("该建筑", "此构建"),
    ("建筑", "构建"),
    ("QEMU核弹", "QEMU 核心"),
    ("核弹", "核心"),
    ("信贷和许可证", "致谢与许可"),
    ("全额信贷和许可证", "完整致谢与许可"),
    ("医生和帮助", "文档与帮助"),
    ("电子手机", "ePhone"),
    ("来宾RAM", "客户机内存"),
    ("嘉宾RAM", "客户机内存"),
    ("宾客RAM", "客户机内存"),
    ("客人RAM", "客户机内存"),
    ("宾客在跑", "客户机正在运行"),
    ("客座展示", "客户机显示"),
    ("宾客", "客户机"),
    ("来宾", "客户机"),
    ("记忆头室", "可用内存空间"),
    ("内存头室", "可用内存空间"),
    ("头室", "可用空间"),
    ("RAM调制", "内存调优"),
    ("调制此", "调优此"),
    ("弹盘", "ramdisk"),
    ("拉姆盘", "ramdisk"),
    ("股票公司软件", "原厂固件"),
    ("股票固件", "原厂固件"),
    ("股票公司", "原厂"),
    ("不主机", "不提供托管"),
    ("ePhone 不主机", "ePhone 不提供托管"),
    ("不映射文件", "不转存文件"),
    ("不镜像文件", "不转存文件"),
    ("并不反映", "不转存"),
    ("颜色OS", "ColorOS"),
    ("发射OS", "Fire OS"),
    ("发射操作系统", "Fire OS"),
    ("火灾操作系统", "Fire OS"),
    ("火灾 OS", "Fire OS"),
    ("火 OS", "Fire OS"),
    ("氧气OS", "OxygenOS"),
    ("氧气 16", "OxygenOS 16"),
    ("线性OS", "LineageOS"),
    ("线程OS", "LineageOS"),
    ("直系参数", "LineageOS"),
    ("开放和谐", "OpenHarmony"),
    ("开机哈莫尼", "OpenHarmony"),
    ("华威", "华为"),
    ("全球化学品信息倡议", "GSI"),
    ("地质调查局", "GSI"),
    ("一个UI", "One UI"),
    ("1个UI", "One UI"),
    ("核心地位", "核心状态"),
    ("当前喀麦隆", "当前目录"),
    ("机器人VM", "Android 虚拟机"),
    ("机器人 15", "Android 15"),
    ("安卓VM", "Android 虚拟机"),
    ("启动停止", "已停止启动"),
    ("电源关闭", "正在关机"),
    ("断电", "关机"),
    ("停电", "关机"),
    ("系统图像", "系统镜像"),
    ("磁盘图像", "磁盘镜像"),
    ("原始图像", "原始镜像"),
    ("可启动的图像", "可启动镜像"),
    ("手机图像", "手机系统镜像"),
    ("GSI 图像", "GSI 镜像"),
    ("自由图像", "自由镜像"),
    ("图像规则", "镜像规则"),
]


def polish_translation(zh: str) -> str:
    for pattern, replacement in POLISH_RULES:
        if pattern.startswith("r") or any(ch in pattern for ch in r"\d[]()$^.*?"):
            zh = re.sub(pattern, replacement, zh)
        else:
            zh = zh.replace(pattern, replacement)
    zh = re.sub(r"[ \t]{2,}", " ", zh)
    zh = re.sub(r"\s+([，。；：、）】])", r"\1", zh)
    zh = re.sub(r"([（【])\s+", r"\1", zh)
    return zh.strip()


def load_auto_translations() -> tuple[dict[str, str], list[dict]]:
    if not AUTO_MAP.exists():
        return {}, []
    rows = json.loads(AUTO_MAP.read_text())
    mapping: dict[str, str] = {}
    rejected = []
    for row in rows:
        en = row["template"]
        zh = polish_translation((row.get("zh") or "").strip())
        if not zh or zh == en:
            continue
        problems = placeholder_problems(en, zh)
        if problems:
            rejected.append({"template": en, "zh": zh, "problems": problems})
            continue
        mapping[en] = zh
    return mapping, rejected


def load_manual_translations() -> dict[str, str]:
    if not MANUAL_MAP.exists():
        return {}
    data = json.loads(MANUAL_MAP.read_text())
    if isinstance(data, dict):
        return {str(k): str(v) for k, v in data.items() if str(v).strip()}
    return {row["template"]: row["zh"] for row in data if row.get("zh", "").strip()}


def main() -> None:
    templates = json.loads(TEMPLATE_FILE.read_text())
    zh_by_id = load_map()
    zh_by_template, rejected_auto = load_auto_translations()
    manual = load_manual_translations()
    # Manual overrides may include short labels intentionally excluded from templates.json.
    for en, zh in manual.items():
        # Manual Chinese may omit English-only plural suffix placeholders, but must not invent any.
        extra = []
        for pat in [r"\{\d+\}", r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[a-zA-Z@]"]:
            a = set(re.findall(pat, en))
            b = set(re.findall(pat, zh))
            if not b <= a:
                extra.append(f"{pat}: {sorted(b - a)}")
        if extra:
            raise SystemExit(f"manual translation has invalid placeholders for {en!r}: {extra}")
        zh_by_template[en] = zh
    for sid, zh in zh_by_id.items():
        idx = int(sid) - 1
        if idx < 0 or idx >= len(templates):
            raise SystemExit(f"translation id out of range: {sid}")
        en = templates[idx]["template"]
        problems = placeholder_problems(en, zh)
        if problems:
            raise SystemExit(f"id {sid} placeholder mismatch: {'; '.join(problems)}\nEN={en}\nZH={zh}")
        zh_by_template[en] = zh

    occurrences = collect(str(ROOT / "ePhone"))
    lines_by_file: dict[str, list[str]] = {}
    risky_templates: dict[str, list[str]] = {}
    for occ in occurrences:
        path = occ["path"]
        if path not in lines_by_file:
            lines_by_file[path] = Path(path).read_text().splitlines()
        lines = lines_by_file[path]
        line = lines[occ["line"] - 1] if occ["line"] <= len(lines) else ""
        if RISKY_LINE.search(line):
            risky_templates.setdefault(occ["template"], []).append(f"{path}:{occ['line']}")
    by_file: dict[str, list[dict]] = {}
    for occ in occurrences:
        by_file.setdefault(occ["path"], []).append(occ)

    dry_run = "--dry-run" in sys.argv
    changed_files = 0
    replaced = 0
    skipped_risky = []
    for en, locs in risky_templates.items():
        if en in zh_by_template:
            skipped_risky.append({"template": en, "locations": locs[:8]})

    for path_str, occs in by_file.items():
        path = Path(path_str)
        source = path.read_text()
        lines = source.splitlines()
        edits = []
        for occ in occs:
            en = occ["template"]
            zh = zh_by_template.get(en)
            if zh is None or zh == en:
                continue
            if en in risky_templates:
                continue
            exprs = [s.value for s in split_segments(occ["content"]) if s.kind == "expr"]
            try:
                new_content = render(zh, exprs, multiline=(occ.get("quote") == '"""'))
            except Exception as exc:
                skipped_risky.append({"template": en, "locations": [f"{path}:{occ['line']}"], "error": str(exc)})
                continue
            edits.append((occ["content_start"], occ["content_end"], new_content))
        if not edits:
            continue
        if not dry_run:
            # Apply from end to start so offsets stay valid.
            for cs, ce, new_content in sorted(edits, key=lambda x: x[0], reverse=True):
                source = source[:cs] + new_content + source[ce:]
            path.write_text(source)
        changed_files += 1
        replaced += len(edits)
        print(f"{path}: {'would replace' if dry_run else 'replaced'} {len(edits)}")

    report = {
        "mode": "dry-run" if dry_run else "write",
        "changed_files": changed_files,
        "replacements": replaced,
        "rejected_auto": rejected_auto,
        "risky_templates": skipped_risky,
    }
    (ROOT / "apply-report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2))
    print(f"changed_files={changed_files} replacements={replaced}")
    print(f"rejected_auto={len(rejected_auto)} risky_skipped={len(skipped_risky)}")
    print(f"report={ROOT / 'apply-report.json'}")


if __name__ == "__main__":
    main()
