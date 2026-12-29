#!/usr/bin/env python3
"""Build exact-template manual zh-Hans overrides.

Keys are compared after stripping leading/trailing whitespace so multiline
report templates remain readable here. Values still replace the complete
original Swift literal, including its original surrounding whitespace.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# 仅放需要人工定稿的界面文案；技术标识、URL、SF Symbols、颜色值不在此表。
STRIPPED: dict[str, str] = {
    # 通用操作
    "Done": "完成",
    "Cancel": "取消",
    "Save": "保存",
    "Delete {0}?": "删除 {0}？",
    "Check again": "重新检查",
    "Copied": "已复制",
    "Copy report": "复制报告",
    "Yes": "是",
    "No": "否",
    "On": "开",
    "Off": "关",

    # 设置主页
    "Settings": "设置",
    "Model": "型号",
    "Chip": "芯片",
    "Not in ePhone's list": "不在 ePhone 支持列表中",
    "iOS": "iOS 系统",
    "{0} core{1}": "{0} 个核心",
    "Memory": "内存",
    "Free for ePhone": "可供 ePhone 使用",
    "Not reported": "未报告",
    "Safe guest memory": "客户机安全内存",
    "This iPhone": "本机 iPhone",
    "Read from this iPhone when Settings opens. Safe guest memory is the room left for a guest after QEMU and the app.":
        "打开设置时会读取本机信息。客户机安全内存是扣除 QEMU 和 ePhone 自身占用后，仍可分配给虚拟机的内存空间。",
    "No phones yet. Each new phone starts at the recommended RAM for this iPhone.":
        "还没有手机。每部新手机都会先使用本机推荐内存。",
    "Optimise all phones": "一键优化全部手机",
    "Device check and recommendations": "设备检查与建议",
    "RAM tuning": "内存调优",
    "The recommended RAM comes from this iPhone's memory headroom. Optimise all phones sets every QEMU phone to the value recommended for this iPhone. The fixed-RAM iPhone 3G is skipped.":
        "推荐内存根据本机可用内存空间计算。“一键优化全部手机”会把每部 QEMU 手机都设置为本机推荐值；内存固定的 iPhone 3G 会跳过。",
    "Plain files · no QEMU boot disk": "普通文件 · 无 QEMU 启动盘",
    "Fixed {0} · S5LBox engine": "固定 {0} · S5LBox 引擎",
    "Stored {0} · Recommended {1}": "已保存 {0} · 推荐 {1}",
    "{0}, plain files, RAM not used": "{0}，普通文件，不使用内存设置",
    "{0}, fixed RAM": "{0}，固定内存",
    "Change RAM for {0}": "调整 {0} 的内存",
    "updated {0} phone{1}": "已更新 {0} 部手机",
    "{0} already at the recommended RAM": "{0} 已处于推荐内存",
    "skipped {0} phone{1} with fixed RAM": "已跳过 {0} 部固定内存手机",
    "{0} could not be saved": "无法保存 {0}",
    "No changes.": "没有更改。",

    "JIT": "JIT",
    "Debugger": "调试器",
    "Attached": "已附加",
    "Not attached": "未附加",
    "JIT core in this build": "此构建包含 JIT 核心",
    "get-task-allow": "get-task-allow",
    "Provisioning profile": "描述文件",
    "Emulator core": "模拟器核心",
    "Installed": "已安装",
    "Missing": "缺失",
    "JIT and signing details": "JIT 与签名详情",
    "Core setup": "核心设置",
    "JIT and signing": "JIT 与签名",

    "Free space": "可用空间",
    "Total space": "总容量",
    "ePhone data": "ePhone 数据",
    "Calculating...": "计算中…",
    "Phones": "手机",
    "Storage": "存储空间",
    "ePhone data is the size of the phone folders in Documents/ePhones.":
        "ePhone 数据指 Documents/ePhones 中各手机文件夹占用的空间。",

    "Join the Discord server": "加入 Discord 服务器",
    "Community": "社区",
    "Get help, report bugs, ask for new features and hear about updates first on the ePhone Discord server.":
        "可在 ePhone 的 Discord 服务器获取帮助、反馈问题、提出新功能建议，并第一时间了解更新。",
    "Credits and licenses": "致谢与许可",
    "Docs and help": "文档与帮助",
    "Version": "版本",
    "About": "关于",
    "ePhone is a native SwiftUI app that runs phone systems with QEMU and the S5LBox S5L8900 engine for classic iPhone.":
        "ePhone 是一款原生 SwiftUI 应用，通过 QEMU 运行多种手机系统，并通过 S5LBox S5L8900 引擎运行经典 iPhone 系统。",
    "Emulator engines": "模拟器引擎",
    "Firmware and tools": "固件与工具",
    "Full credits and licenses": "查看完整致谢与许可",
    "Images and trademarks": "镜像与商标",
    "Credits": "致谢",

    # 核心设置页
    "Emulator Core": "模拟器核心",
    "Core file found": "已找到核心文件",
    "No {0} core in this build": "此构建不包含 {0} 核心",
    "A core for another mode is loaded": "已加载其他模式的核心",
    "This IPA has no QEMU engine": "此 IPA 不包含 QEMU 引擎",
    "CORE STATUS": "核心状态",
    "The QEMU core is loaded. Boot can start this phone.": "QEMU 核心已加载，可以启动这部手机。",
    "A QEMU core is loaded for another brand or JIT mode. The next Boot loads the right core.":
        "当前加载的 QEMU 核心适用于其他品牌或 JIT 模式；下次启动时会加载正确的核心。",
    "The QEMU core is in this app bundle. Boot loads it automatically; the test below is only a check.":
        "QEMU 核心已内置在 App 包中，启动时会自动加载；下方测试仅用于检查。",
    "A QEMU core file is on this device. Boot loads it automatically.":
        "本机已有 QEMU 核心文件，启动时会自动加载。",
    "This app bundle has no QEMU core. Boot stops until a compatible core is added.":
        "此 App 包不包含 QEMU 核心；在添加兼容核心前无法启动。",
    "The core is signed and loaded. Close this screen and tap Boot.":
        "核心已签名并加载。关闭本页面，然后点击“启动”。",
    "The loaded core does not match this phone. Stop any running phone; the next Boot loads the right core.":
        "已加载的核心与这部手机不匹配。请停止正在运行的手机；下次启动时会加载正确的核心。",
    "FILES ePhone LOOKS FOR": "ePhone 查找的文件",
    "FOLDERS ePhone SEARCHES": "ePhone 搜索的文件夹",
    "NOTES": "说明",
    "Testing the core...": "正在测试核心…",
    "Test the core": "测试核心",
    "Add a core file (TrollStore only)": "添加核心文件（仅 TrollStore）",
    "Added {0} to ePhone/cores. Boot loads it.": "已将 {0} 添加到 ePhone/cores，启动时会自动加载。",
    "Added {0}, but ePhone cannot use it right now. Expected {1} or {2}.":
        "已添加 {0}，但 ePhone 当前无法使用；需要 {1} 或 {2}。",
    "Core loaded, but it has no frame copy hook (ephone_qemu_copy_frame). ePhone cannot show its screen safely. The core was unloaded. {0}":
        "核心已加载，但缺少画面复制接口（ephone_qemu_copy_frame）。ePhone 无法安全显示其屏幕，因此已卸载该核心。{0}",

    # JIT 与签名页
    "Core in the app. Boot loads it automatically.": "核心已内置在 App 中，启动时自动加载。",
    "QEMU core": "QEMU 核心",
    "Loaded: {0} ({1})": "已加载：{0}（{1}）",
    "This ad-hoc build has no provisioning profile. Re-sign with AltStore, SideStore, Sideloadly, Feather or Scarlet, install, then tap Check again.":
        "此临时构建不包含描述文件。请使用 AltStore、SideStore、Sideloadly、Feather 或 Scarlet 重签并安装，然后点击“重新检查”。",
    "JIT Details": "JIT 详情",
    "Debugger attached": "调试器已附加",
    "Executable memory writable": "可执行内存可写",
    "Ready for this session": "本次会话已就绪",
    "Not granted yet — tap Enable JIT in StikDebug, then Boot":
        "尚未授权 — 请在 StikDebug 中点击“启用 JIT”，然后启动",
    "Secure kernel": "安全内核",
    "JIT ON": "JIT 已开启",
    "JIT OFF": "JIT 已关闭",
    "WHY JIT IS OFF": "JIT 关闭原因",
    "EMULATOR CORE": "模拟器核心",
    "No core is in this app build.": "此 App 构建中没有核心。",
    "STIKDEBUG STEPS": "StikDebug 操作步骤",
    "Enable JIT in StikDebug": "在 StikDebug 中启用 JIT",
    "JIT build": "JIT 构建",
    "interpreter build": "解释器构建",
    "JIT status": "JIT 状态",
    "JIT is off": "JIT 已关闭",
    "JIT is on": "JIT 已开启",
    "JIT and signing": "JIT 与签名",
    "JIT & Signing": "JIT 与签名",
    "JIT & signing": "JIT 与签名",
    "JIT and signing details": "JIT 与签名详情",
    "PROBE SUMMARY": "探测摘要",
    "ePhone JIT report\n        iOS: {0}\n        JIT on: {1}\n        Debugger attached: {2}\n        Executable memory writable: {3}\n        JIT core in build: {4}\n        JIT memory ready: {5}\n        get-task-allow: {6}\n        Profile: {7}\n        Core: {8} ({9})\n        Probe: {10}":
        "ePhone JIT 报告\n        iOS：{0}\n        JIT 已开启：{1}\n        调试器已附加：{2}\n        可执行内存可写：{3}\n        构建包含 JIT 核心：{4}\n        JIT 内存已就绪：{5}\n        get-task-allow：{6}\n        描述文件：{7}\n        核心：{8}（{9}）\n        探测：{10}",

    # 内存与资源页
    "Guest RAM": "客户机内存",
    "Plain files: this phone has no QEMU boot disk, so guest RAM does not apply.":
        "普通文件：这部手机没有 QEMU 启动盘，因此不能设置客户机内存。",
    "Fixed at 128 MB: iPhone OS 3 runs on the S5LBox S5L8900 machine, which has 128 MB of RAM.":
        "固定为 128 MB：iPhone OS 3 运行在 S5LBox S5L8900 机型上，该芯片只有 128 MB 内存。",
    "Fixed at {0}: the current iOS memory headroom leaves no other value.":
        "固定为 {0}：当前 iOS 可用内存空间不支持其他数值。",
    "iPhone OS 3 uses the fixed 128 MB of RAM of the iPhone 3G's S5L8900 chip. The S5LBox engine sets this automatically.":
        "iPhone OS 3 使用 iPhone 3G 的 S5L8900 芯片固定 128 MB 内存，由 S5LBox 引擎自动设置。",
    "{0} MB": "{0} MB",
    "Recommended value is set": "已设置为推荐值",
    "Use recommended: {0}": "使用推荐值：{0}",
    "Not started (plain files)": "未启动（普通文件）",
    "Not used": "未使用",
    "Engine": "引擎",
    "S5LBox S5L8900 · fixed 128 MB RAM": "S5LBox S5L8900 · 固定 128 MB 内存",
    "Stored setting": "已保存设置",
    "QEMU will receive": "QEMU 实际获得",
    "{0} MB RAM · {1} cores": "{0} MB 内存 · {1} 个核心",
    "Recommended for this iPhone": "本机推荐值",
    "Allowed range": "允许范围",
    "{0} to {1} MB": "{0}–{1} MB",
    "{0} · {1} cores · {2} RAM": "{0} · {1} 个核心 · {2} 内存",
    "Architecture": "架构",
    "This phone holds plain files and does not start QEMU. A RAM change has no effect on it.":
        "这部手机仅保存普通文件，不会启动 QEMU；修改内存对它无效。",
    "iPhone OS 3 runs with the iPhone 3G's fixed 128 MB of RAM. There is no RAM setting to save for this phone.":
        "iPhone OS 3 使用 iPhone 3G 固定的 128 MB 内存，这部手机没有可保存的内存设置。",
    "RAM and resources": "内存与资源",
    "The RAM setting could not be saved.": "内存设置保存失败。",

    # 设备检查/一键优化页
    "Own kernel": "自带内核",
    "Android VM": "Android 虚拟机",
    "Vendor GSI": "厂商 GSI",
    "Upstream QEMU image": "上游 QEMU 镜像",
    "x86-64 QEMU image": "x86-64 QEMU 镜像",
    "x86-64 emulator disk": "x86-64 模拟器磁盘",
    "x86 VM disk": "x86 虚拟机磁盘",
    "Stock firmware, QEMU ARM": "原厂固件，QEMU ARM",
    "Fire HD 10 update, QEMU ARM": "Fire HD 10 更新包，QEMU ARM",
    "My iPhone": "我的 iPhone",
    "iOS {0}": "iOS {0}",
    "ePhone reads this iPhone each time you open this page.": "每次打开本页面时，ePhone 都会读取本机信息。",
    "THIS IPHONE": "本机信息",
    "Identifier": "设备标识",
    "iPhone memory": "iPhone 内存",
    "Free for ePhone now": "当前可供 ePhone 使用",
    "Not reported by iOS": "iOS 未报告",
    "Safe guest memory now": "当前客户机安全内存",
    "iOS version": "iOS 版本",
    "RECOMMENDED FOR THIS IPHONE": "本机推荐配置",
    "{0} RAM · {1} core{2} · range {3} to {4}": "{0} 内存 · {1} 个核心 · 范围 {3}–{4}",
    "YOUR PHONES": "我的手机",
    "No phones yet.": "还没有手机。",
    "Plain files · no QEMU boot disk · RAM not used": "普通文件 · 无 QEMU 启动盘 · 不使用内存",
    "Fixed 128 MB · S5LBox engine · Optimise skips it": "固定 128 MB · S5LBox 引擎 · 优化时跳过",
    "Stored {0} · QEMU gets {1} now · recommended {2}": "已保存 {0} · QEMU 当前获得 {1} · 推荐 {2}",
    "At boot ePhone uses {0} instead of the stored {1} (profile limits and iOS headroom).":
        "启动时 ePhone 将使用 {0}，而不是已保存的 {1}（受描述文件限制和 iOS 可用内存影响）。",
    "Optimise all phones ({0})": "优化全部手机（{0}）",
    "Sets the recommended RAM on every QEMU phone in your library. Only the fixed-RAM iPhone 3G is skipped.":
        "为资料库中的每部 QEMU 手机设置推荐内存；仅跳过内存固定的 iPhone 3G。",

    # 镜像政策页
    "Image rules": "镜像规则",
    "Not every phone image can ship in an app": "并非每个手机镜像都能内置在 App 中",
    "ePhone uses four simple rules. They keep the app legal and keep your files private.":
        "ePhone 采用四条简单规则，以保证合规并保护你的文件隐私。",
    "Free images can be hosted": "自由镜像可以托管",
    "Owner images are downloaded or linked": "官方镜像仅下载或提供链接",
    "Outside copies are linked, not hosted": "外部副本仅提供链接，不托管",
    "Your images stay yours": "你的镜像始终属于你",
    "CURRENT CATALOGUE": "当前目录",
    "Read the image policy": "查看镜像政策",

    # 下载/解压/错误中的高频残留
    "{0} of {1}": "{0} / {1}",
    "No usable firmware payload was found. {0}": "未找到可用的固件内容。{0}",
    "QEMU · {0}": "QEMU · {0}",
    "The iPhone disk could not be prepared. {0}": "无法准备 iPhone 磁盘。{0}",
    "the archive did not open. {0}": "归档无法打开。{0}",
    "the manifest could not be saved. {0}": "清单保存失败。{0}",
    "the old system image could not be set aside. {0}": "无法移开旧系统镜像。{0}",
    "Power Off": "关机",
    "Power off": "关机",
    "Powered off": "已关机",
    "Powering off...": "正在关机…",
    "Boot Log": "启动日志",
    "Cancel setup": "取消配置",
    "Setup stopped": "配置已停止",
    "Setup was cancelled.": "配置已取消。",
    "Setup failed": "配置失败",
    "Setup finished": "配置完成",
    "Downloading {0}": "正在下载 {0}",
    "Download {0}": "下载 {0}",
    "Download and add": "下载并添加",
    "Download finished ({0}).": "下载完成（{0}）。",
    "Cloning…": "正在克隆…",
    "Stopping…": "正在停止…",
    "Try Again": "重试",
    "Try again": "重试",

    # 目录、来源和进度
    "YOUR FILE": "你的文件",
    "YOUR PHONES": "我的手机",
    "Your imported disk": "你导入的磁盘",
    "Your imported file": "你导入的文件",
    "Bring your own": "自备文件",
    "Device only": "仅设备",
    "No image": "无镜像",
    "PC guide": "PC 指南",
    "PC installer": "PC 安装器",
    "One-tap preset": "一键预设",
    "Vendor GSI": "厂商 GSI",
    "Free image": "自由镜像",
    "Free images can be hosted": "自由镜像可以托管",
    "Owner download": "官方下载",
    "Outside source": "外部来源",
    "Image rules": "镜像规则",
    "UEFI firmware": "UEFI 固件",
    "UEFI variables": "UEFI 变量",
    "Ubuntu Touch": "Ubuntu Touch",
    "Windows Phone": "Windows Phone",
    "windows phone": "Windows Phone",
    "Windows 10 Mobile": "Windows 10 Mobile",
    "Windows 10 Mobile 14393": "Windows 10 Mobile 14393",
    "XOS 14": "XOS 14",
    "XOS 14 GSI": "XOS 14 GSI",
    "Xubit / QuantumOS": "Xubit / QuantumOS",
    "Xubit / QuantumOS 1.0 (Built-in)": "Xubit / QuantumOS 1.0（内置）",
    "Xubit / QuantumOS 1.0 (Free phone)": "Xubit / QuantumOS 1.0（免费手机系统）",
    "Xubit · QuantumOS": "Xubit · QuantumOS",
    "webOS (LuneOS)": "webOS（LuneOS）",
    "Volume Up": "调高音量",
    "Volume Down": "调低音量",
    "Volume up": "调高音量",
    "Volume down": "调低音量",
    "not loaded": "未加载",
    "not shipped": "未内置",
    "disk image": "磁盘镜像",
    "plain files · no guest RAM": "普通文件 · 不使用客户机内存",
    "Step 1 of 5 · Device folder": "第 1 步（共 5 步）· 设备文件夹",
    "Step 2 of 5 · Downloading firmware": "第 2 步（共 5 步）· 下载固件",
    "Step 3 of 5 · Extracting and building disks": "第 3 步（共 5 步）· 解压并构建磁盘",
    "Step 4 of 5 · Installing boot files": "第 4 步（共 5 步）· 安装启动文件",
    "Step 5 of 5 · Finalizing": "第 5 步（共 5 步）· 完成配置",
    "Opening the firmware archive…": "正在打开固件归档…",
    "Reading Apple's restore manifest…": "正在读取 Apple 恢复清单…",
    "Finding the kernel, device tree and root filesystem…": "正在查找内核、设备树和根文件系统…",
    "Extracting files…": "正在解压文件…",
    "Decrypting the firmware…": "正在解密固件…",
    "Decompressing the kernel…": "正在解压内核…",
    "Expanding the root filesystem image…": "正在展开根文件系统镜像…",
    "Verifying the unpacked files…": "正在校验解压后的文件…",
    "ePhone/1.0 (iOS)": "ePhone/1.0 (iOS)",

    # JIT、核心、镜像政策等嵌套说明
    "This build does not include a QEMU core for {0}. The bundle ships the ARM64 and x86_64 QEMU cores; the iPhone uses S5LBox.":
        "此构建不包含适用于 {0} 的 QEMU 核心。安装包内置 ARM64 和 x86_64 QEMU 核心；iPhone 使用 S5LBox 引擎。",
    "The bundle ships the ARM64 core (Android, Linux ARM64, Huawei, Xubit, GSI and ARM guests) and the x86_64 core (Linux x86 preset, Palm, BlackBerry and Windows Phone). The iPhone uses S5LBox.":
        "安装包内置 ARM64 核心（适用于 Android、Linux ARM64、华为、Xubit、GSI 和其他 ARM 客户机）以及 x86_64 核心（适用于 Linux x86 预设、Palm、BlackBerry 和 Windows Phone）。iPhone 使用 S5LBox。",
    "Keep the Frameworks folder when you re-sign the IPA, so the signing tool signs the core too.":
        "重签 IPA 时请保留 Frameworks 文件夹，签名工具才会同时为核心签名。",
    "iOS does not let an app download new executable code and load it. A normal install needs the core inside the signed app. The import below only works on a device that allows unsigned code, for example TrollStore.":
        "iOS 不允许 App 下载并加载新的可执行代码。普通安装方式要求核心位于已签名的 App 包内；下方导入仅适用于允许未签名代码的设备，例如 TrollStore。",
    "The {0} build uses {1}. JIT is {2} right now. When JIT is ON, ePhone tries the JIT core first (reusing this session's JIT memory after StikDebug grants it) and falls back to the interpreter core if no JIT memory is available. When JIT is OFF, it uses the interpreter core.":
        "{0} 构建使用 {1}。当前 JIT 为{2}。JIT 开启时，ePhone 会优先尝试 JIT 核心（StikDebug 授权后会在本次会话中复用 JIT 内存）；如果没有可用的 JIT 内存，则回退到解释器核心。JIT 关闭时使用解释器核心。",
    "The core must be built for arm64 iOS, export qemu_main (or ephone_qemu_main) and ephone_qemu_copy_frame, and be signed with the same certificate as ePhone. A core without the frame copy hook is unloaded.":
        "核心必须面向 arm64 iOS 构建，导出 qemu_main（或 ephone_qemu_main）和 ephone_qemu_copy_frame，并使用与 ePhone 相同的证书签名。缺少画面复制接口的核心会被卸载。",
    "A stock qemu-ios build uses a different loader interface and library name. It will not load unless it is built with these hooks.":
        "原版 qemu-ios 构建使用不同的加载接口和库名称；除非加入这些钩子，否则无法加载。",
    "A core is only the CPU emulator. A bootable firmware image is still required. The iPhone tile does not use QEMU: it runs the bundled S5LBox S5L8900 engine.":
        "核心只是 CPU 模拟器，仍需可启动的固件镜像。iPhone 卡片不使用 QEMU，而是运行内置的 S5LBox S5L8900 引擎。",
    "JIT ON means a JIT core is in this app and either a debugger is attached, or this session already holds a prepared JIT region. ePhone then loads the JIT core. With Xcode or another debugger on a device without TXM, the core makes its own executable mapping. On TXM, it asks StikDebug for executable memory through the universal.js script on the first JIT boot and reuses that region afterwards. If both routes fail, ePhone loads the interpreter core instead. JIT OFF uses the interpreter core.":
        "JIT 开启表示 App 内存在 JIT 核心，并且已附加调试器，或本次会话已有准备好的 JIT 内存区域，此时 ePhone 会加载 JIT 核心。在没有 TXM 的设备上使用 Xcode 或其他调试器时，核心会自行建立可执行映射。在 TXM 设备上，首次 JIT 启动时会通过 universal.js 脚本向 StikDebug 申请可执行内存，之后复用该区域。如果两条路径都失败，ePhone 会改为加载解释器核心。JIT 关闭时使用解释器核心。",

    "Install ePhone with AltStore, SideStore, Sideloadly, Feather or Scarlet and a development certificate.":
        "请使用 AltStore、SideStore、Sideloadly、Feather 或 Scarlet 与开发证书安装 ePhone。",
    "Confirm get-task-allow shows Present above.":
        "确认上方 get-task-allow 显示为“存在”。",
    "Install StikDebug and its pairing file. Turn on LocalDevVPN.":
        "安装 StikDebug 及其配对文件，并打开 LocalDevVPN。",
    "Tap Enable JIT in StikDebug below, or in StikDebug long-press ePhone, assign the universal.js script, and attach. Confirm the request and keep StikDebug open.":
        "在下方 StikDebug 中点击“启用 JIT”；也可以在 StikDebug 中长按 ePhone，指定 universal.js 脚本后附加。请确认授权请求并保持 StikDebug 打开。",
    "Return to ePhone and tap Check again, then boot a phone. After the first JIT boot, StikDebug can be closed for this app session.":
        "返回 ePhone 并点击“重新检查”，然后启动手机。首次 JIT 启动完成后，本次 App 会话中可以关闭 StikDebug。",
    "StikDebug needs iOS 17.4 or later. This device runs iOS {0}. Use Xcode or another debugger to attach to ePhone.":
        "StikDebug 需要 iOS 17.4 或更高版本。本机为 iOS {0}，请使用 Xcode 或其他调试器附加到 ePhone。",
    "StikDebug can only attach to an app signed with a development certificate. A distribution or enterprise certificate never works.":
        "StikDebug 只能附加到使用开发证书签名的 App；分发证书或企业证书无法使用。",
    "With JIT ON, the JIT core first tries its own executable mapping, which covers Xcode or another debugger without TXM. On TXM devices it asks StikDebug for a 128 MiB executable region through the universal.js script. StikDebug detaches once the region is ready, and ePhone reuses that region for later boots until the app restarts. If no mapping can be made, ePhone falls back to the interpreter core.":
        "JIT 开启时，JIT 核心会先尝试自行建立可执行映射；在没有 TXM 的设备上，这适用于 Xcode 或其他调试器。在 TXM 设备上，它会通过 universal.js 脚本向 StikDebug 申请 128 MiB 可执行区域。区域准备好后 StikDebug 会分离，ePhone 会在 App 重启前的后续启动中复用该区域。如果无法建立映射，ePhone 会回退到解释器核心。",

    "If the image and the software needed to run it are free, ePhone can host a copy. Xubit (QuantumOS) is this kind of image. Ubuntu Touch is free software too: ePhone hosts a compressed copy of UBports' mainline amd64 image.":
        "如果镜像及其运行所需软件均为自由软件，ePhone 可以托管副本。Xubit（QuantumOS）就属于这类镜像；Ubuntu Touch 也是自由软件，ePhone 托管了 UBports 主线 amd64 镜像的压缩副本。",
    "Apple and vendor images stay on the owner's server. The app downloads from that server or opens its page. ePhone does not mirror the file.":
        "Apple 和各厂商镜像仍保存在所有者的服务器上。App 会从对应服务器下载或打开其页面，ePhone 不会转存该文件。",
    "Some files live on a community archive, not on the owner's server. The Windows 10 Mobile x86 disk, the HyperOS 2 GSI and the One UI 8 GSI are three: the app downloads them from the Internet Archive and ePhone does not mirror them. The OxygenOS 16 GSI comes from Mystic GSI's SourceForge folder. Microsoft's, Xiaomi's, Samsung's or OnePlus's terms still apply.":
        "部分文件位于社区归档而非所有者服务器，例如 Windows 10 Mobile x86 磁盘、HyperOS 2 GSI 和 One UI 8 GSI：App 会从互联网档案馆下载，ePhone 不转存这些文件。OxygenOS 16 GSI 来自 Mystic GSI 的 SourceForge 文件夹；Microsoft、小米、三星或 OnePlus 的许可条款仍然适用。",
    "On most tiles you can import a file you are licensed to use. It stays in the app's storage and is never uploaded.":
        "在大多数卡片中，你可以导入自己有权使用的文件。文件只保存在 App 存储中，绝不会被上传。",
    "A file being online does not give ePhone the right to redistribute it. Apple and Microsoft system images are not bundled.":
        "文件可以在线获取，并不代表 ePhone 有权重新分发它。Apple 和 Microsoft 系统镜像不会内置在安装包中。",
    "The recommendation comes from the memory iOS reports and the phone's tested defaults. It lowers the risk of a low-memory stop, but it cannot promise that iOS will never stop the app. Close other apps before a boot to free the most memory.":
        "推荐值根据 iOS 报告的内存和各机型经过测试的默认值计算，可降低因内存不足被系统停止的风险，但不能保证 iOS 绝不会停止 App。启动前关闭其他 App 可释放更多内存。",
}


def main() -> None:
    templates = json.loads((ROOT / "templates.json").read_text())
    by_stripped = {item["template"].strip(): item["template"] for item in templates}
    out: dict[str, str] = {}
    # 纯机型、芯片和版本号不翻译，避免模型把 Pro/Max/Plus 译成普通词语。
    preserve = re.compile(
        r"^(?:Apple\s+[A-Za-z0-9 .]+|iPhone(?:\s+(?:SE|Air|Duo|\d+[a-z]?))*(?:\s+(?:Pro\s+Max|Pro|Plus|mini))?|iPad(?:\s+[A-Za-z0-9 .()]+)?|iOS\s+\d+(?:\.\d+)*|Fire OS\s+[\d.]+|HyperOS\s+[\d.]+|ColorOS\s+[\d.]+|One UI\s+[\d.]+|OxygenOS\s+[\d.]+|HarmonyOS\s+[\d.]+|LineageOS\s+[\d.]+|OpenHarmony\s+[\d.]+|XOS\s+[\d.]+|HiOS\s+[\d.]+)$"
    )
    for item in templates:
        en = item["template"]
        if len(en) <= 80 and preserve.fullmatch(en.strip()):
            out[en] = en

    missing = []
    for key, zh in STRIPPED.items():
        exact = by_stripped.get(key.strip())
        if exact is not None:
            out[exact] = zh
        elif key == key.strip():
            # Short single-word UI labels may have been excluded from templates.json.
            out[key] = zh
        else:
            missing.append(key)
    if missing:
        raise SystemExit("以下人工文案键未匹配到模板，请核对原文：\n" + "\n".join(missing))
    (ROOT / "translations.manual.json").write_text(
        json.dumps(out, ensure_ascii=False, indent=2) + "\n"
    )
    print(f"manual overrides: {len(out)}")


if __name__ == "__main__":
    main()
