//
//  JITStatusView.swift
//  ePhone
//
//  Explains the current acceleration mode, the get-task-allow entitlement and
//  how to attach StikDebug.
//

import SwiftUI
import UIKit

struct JITStatusSheet: View {
    @Environment(\.presentationMode) private var presentationMode
    @State private var status: JITStatus
    @State private var coreInstalled: Bool
    @State private var coreSummary: String
    @State private var coreIsJIT: Bool
    @State private var copied = false
    private let coreTarget: CoreSetupTarget?
    var onChange: ((JITStatus) -> Void)?

    init(status: JITStatus,
         coreTarget: CoreSetupTarget? = nil,
         onChange: ((JITStatus) -> Void)? = nil) {
        let loaded = Self.loadedCoreSummary()
        _status = State(initialValue: status)
        _coreInstalled = State(initialValue: coreTarget?.installed ?? QEMUCoreSupport.hasAnyCore())
        _coreSummary = State(initialValue: loaded.text)
        _coreIsJIT = State(initialValue: loaded.isJIT)
        self.coreTarget = coreTarget
        self.onChange = onChange
    }

    /// Name and build type of the core the bridge currently holds.
    private static func loadedCoreSummary() -> (text: String, isJIT: Bool) {
        guard ephone_qemu_core_available() == 1 else {
            return ("核心已内置在 App 中，启动时自动加载。", false)
        }
        let path = String(cString: ephone_qemu_core_path())
        let name = path.isEmpty ? "QEMU 核心" : (path as NSString).lastPathComponent
        let isJIT = ephone_qemu_interpreter_core() != 1
        return ("已加载：\(name)（\(isJIT ? "JIT build" : "interpreter build")）", isJIT)
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        statusRows
                        if !status.signing.hasProvisioningProfile {
                            Text("此临时构建不包含描述文件。请使用 AltStore、SideStore、Sideloadly、Feather 或 Scarlet 重签并安装，然后点击“重新检查”。")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(.orange.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if status.isActive {
                            activeNote
                        } else {
                            enableSection
                        }
                        coreSection
                        stepsSection
                        probeSection
                        actions
                    }
                    .padding(20)
                }
            }
            .navigationTitle("JIT 与签名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
        .onAppear {
            refresh(notify: false)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((status.isActive ? Color.green : Color.orange).opacity(0.16))
                    .frame(width: 52, height: 52)
                Image(systemName: status.isActive ? "bolt.fill" : "tortoise.fill")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(status.isActive ? .green : .orange)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(status.titleText)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text(status.subtitleText)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(status.isActive ? .green.opacity(0.9) : .orange.opacity(0.9))
            }
        }
    }

    private var statusRows: some View {
        VStack(spacing: 0) {
            row("调试器已附加", value: status.isDebugged ? "是" : "否",
                color: status.isDebugged ? .green : .white.opacity(0.45))
            divider
            row("此构建包含 JIT 核心", value: status.hasJITCore ? "是" : "否",
                color: status.hasJITCore ? .green : .white.opacity(0.45))
            divider
            row("可执行内存可写",
                value: status.hasJitRegion ? "本次会话已就绪" : (status.hasExecutableMemory ? "是" : (status.usesStikDebugGrant ? "尚未授权 — 请在 StikDebug 中点击“启用 JIT”，然后启动" : "否")),
                color: (status.hasJitRegion || status.hasExecutableMemory) ? .green : (status.usesStikDebugGrant ? .orange.opacity(0.9) : .white.opacity(0.45)))
            divider
            row("get-task-allow", value: status.signing.getTaskAllow.label,
                color: status.signing.getTaskAllow == .present ? .green : .orange)
            divider
            row("描述文件", value: status.signing.profileSummary,
                color: status.signing.hasProvisioningProfile ? .white.opacity(0.8) : .orange.opacity(0.9))
            divider
            row("安全内核", value: status.secureKernelEnabled ? "开" : "关",
                color: status.secureKernelEnabled ? .orange : .green)
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color.white.opacity(0.08), lineWidth: 0.7))
    }

    private var divider: some View {
        Divider().background(Color.white.opacity(0.08))
    }

    private var activeNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("JIT 已开启")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.green.opacity(0.8))
            Text(status.detailText)
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var enableSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("JIT 关闭原因")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            Text(status.detailText)
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
            if status.signing.getTaskAllow != .present {
                Text(status.signing.entitlementDetail)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(.orange.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("模拟器核心")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            HStack(spacing: 6) {
                Image(systemName: coreInstalled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(coreInstalled ? (coreIsJIT ? .green : .white.opacity(0.7)) : .orange)
                Text(coreInstalled ? coreSummary : "此 App 构建中没有核心。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("StikDebug 操作步骤")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))

            if #available(iOS 17.4, *) {
                step(1, "请使用 AltStore、SideStore、Sideloadly、Feather 或 Scarlet 与开发证书安装 ePhone。")
                step(2, "确认上方 get-task-allow 显示为“存在”。")
                step(3, "安装 StikDebug 及其配对文件，并打开 LocalDevVPN。")
                step(4, "在下方 StikDebug 中点击“启用 JIT”；也可以在 StikDebug 中长按 ePhone，指定 universal.js 脚本后附加。请确认授权请求并保持 StikDebug 打开。")
                step(5, "返回 ePhone 并点击“重新检查”，然后启动手机。首次 JIT 启动完成后，本次 App 会话中可以关闭 StikDebug。")
            } else {
                Text("StikDebug 需要 iOS 17.4 或更高版本。本机为 iOS \(UIDevice.current.systemVersion)，请使用 Xcode 或其他调试器附加到 ePhone。")
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundColor(.orange.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("StikDebug 只能附加到使用开发证书签名的 App；分发证书或企业证书无法使用。")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)

            Text("JIT 开启时，JIT 核心会先尝试自行建立可执行映射；在没有 TXM 的设备上，这适用于 Xcode 或其他调试器。在 TXM 设备上，它会通过 universal.js 脚本向 StikDebug 申请 128 MiB 可执行区域。区域准备好后 StikDebug 会分离，ePhone 会在 App 重启前的后续启动中复用该区域。如果无法建立映射，ePhone 会回退到解释器核心。")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(index)")
                .font(.system(size: 8, weight: .heavy, design: .rounded))
                .foregroundColor(.black)
                .frame(width: 15, height: 15)
                .background(Circle().fill(Color.orange.opacity(0.9)))
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var probeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("探测摘要")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            Text(status.summary)
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundColor(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        VStack(spacing: 9) {
            Button(action: { refresh(notify: true) }) {
                Label("重新检查", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.green.opacity(0.9)))
            }
            .buttonStyle(PlainButtonStyle())

            if canOpenStikDebug {
                Button(action: openStikDebug) {
                    Label("在 StikDebug 中启用 JIT", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.7))
                }
                .buttonStyle(PlainButtonStyle())
            }

            HStack(spacing: 9) {
                Button(action: copyReport) {
                    Label(copied ? "已复制" : "复制报告", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: openStikDebugPage) {
                    Label("StikDebug", systemImage: "safari")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    // MARK: - Actions

    private func row(_ title: String, value: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.75))
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(color)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func refresh(notify: Bool) {
        // Pick up a JIT core copied into the app's folder in Files.
        ephone_qemu_reset_jit_probe()
        status = JITDetector.current()
        coreInstalled = coreTarget?.installed ?? QEMUCoreSupport.hasAnyCore()
        let loaded = Self.loadedCoreSummary()
        coreSummary = loaded.text
        coreIsJIT = loaded.isJIT
        if notify {
            onChange?(status)
        }
    }

    private var stikDebugURL: URL? {
        URL(string: "stikdebug://")
    }

    /// Asks StikDebug to attach to ePhone with universal.js. StikDebug only
    /// auto-assigns that script to known apps, so the request names it.
    private var stikDebugEnableJITURL: URL? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        var components = URLComponents()
        components.scheme = "stikdebug"
        components.host = "enable-jit"
        components.queryItems = [
            URLQueryItem(name: "bundle-id", value: bundleID),
            URLQueryItem(name: "pid", value: String(getpid())),
            URLQueryItem(name: "script-name", value: "universal.js"),
        ]
        return components.url
    }

    private var canOpenStikDebug: Bool {
        guard let url = stikDebugEnableJITURL ?? stikDebugURL else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    private func openStikDebug() {
        guard let url = stikDebugEnableJITURL ?? stikDebugURL else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func openStikDebugPage() {
        guard let url = URL(string: "https://github.com/StikDebug/StikDebug") else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func copyReport() {
        let path = String(cString: ephone_qemu_core_path())
        let loadedName = path.isEmpty ? "无" : (path as NSString).lastPathComponent
        let build = ephone_qemu_core_available() != 1 ? "无" : (coreIsJIT ? "JIT 构建" : "解释器构建")
        let text = """
        ePhone JIT 报告
        iOS：\(UIDevice.current.systemVersion)
        JIT 已开启：\(status.isActive ? "是" : "否")
        调试器已附加：\(status.isDebugged)
        可执行内存可写：\(status.hasExecutableMemory)
        构建包含 JIT 核心：\(status.hasJITCore)
        JIT 内存已就绪：\(status.hasJitRegion)
        get-task-allow：\(status.signing.getTaskAllow.label)
        描述文件：\(status.signing.profileSummary)
        核心：\(loadedName)（\(build)）
        探测：\(status.summary)
        """
        UIPasteboard.general.string = text
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }
}
