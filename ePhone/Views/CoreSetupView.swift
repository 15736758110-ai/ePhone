//
//  CoreSetupView.swift
//  ePhone
//
//  Shows whether this build has a usable QEMU engine, where the app looks for
//  one, and lets the user import and test a core file.
//

import SwiftUI
import UIKit

struct CoreSetupSheet: View {
    private enum Sheet: String, Identifiable {
        case picker
        case jit

        var id: String { rawValue }
    }

    let brand: PhoneBrand
    let architecture: PhoneArchitecture
    var onCoreLoaded: (() -> Void)?

    @Environment(\.presentationMode) private var presentationMode
    @State private var report: QEMUCoreReport
    @State private var activeSheet: Sheet?
    @State private var showPaths = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var isTesting = false

    init(brand: PhoneBrand, architecture: PhoneArchitecture? = nil, onCoreLoaded: (() -> Void)? = nil) {
        self.brand = brand
        let resolved = architecture ?? brand.architecture
        self.architecture = resolved
        self.onCoreLoaded = onCoreLoaded
        _report = State(initialValue: QEMUCoreSupport.report(for: brand, architecture: resolved))
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        if let message = message {
                            messageBanner(message)
                        }
                        explanation
                        if brand.hasShippedCore {
                            expectedFiles
                            actions
                        }
                        searchPaths
                        notes
                    }
                    .padding(20)
                }
            }
            .navigationTitle("模拟器核心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                        .disabled(isTesting)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isTesting)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                DocumentPicker(onPick: { url in
                    activeSheet = nil
                    importCore(url)
                }, onCancel: {
                    activeSheet = nil
                })
            case .jit:
                JITStatusSheet(status: JITDetector.current())
            }
        }
        .onAppear { refresh() }
    }

    // MARK: - Header

    private var header: some View {
        let coreReady = report.isAvailable || report.isFileFound
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((coreReady ? Color.green : Color.orange).opacity(0.16))
                    .frame(width: 52, height: 52)
                Image(systemName: coreReady ? "checkmark.seal.fill" : "cpu")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(coreReady ? .green : .orange)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(report.statusTitle)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text(report.isFileFound
                     ? (report.foundFileName ?? "已找到核心文件")
                     : (!brand.hasShippedCore
                        ? "此构建不包含 \(architecture.displayName) 核心"
                        : (report.bridgeReportsCore
                           ? "已加载其他模式的核心"
                           : "此 IPA 不包含 QEMU 引擎")))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(coreReady ? .green.opacity(0.85) : .orange.opacity(0.9))
                    .lineLimit(2)
            }
        }
    }

    private func messageBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(messageIsError ? .orange : .green)
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill((messageIsError ? Color.orange : Color.green).opacity(0.10)))
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("核心状态")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            Text(coreExplanation)
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
            Text(coreExplanationDetail)
                .font(.system(size: 11, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var coreExplanation: String {
        if !brand.hasShippedCore {
            return "此构建不包含适用于 \(brand.displayName) 的 QEMU 核心。安装包内置 ARM64 和 x86_64 QEMU 核心；iPhone 使用 S5LBox 引擎。"
        }
        if report.isAvailable {
            return "QEMU 核心已加载，可以启动这部手机。"
        }
        if report.bridgeReportsCore {
            return "当前加载的 QEMU 核心适用于其他品牌或 JIT 模式；下次启动时会加载正确的核心。"
        }
        if report.foundInBundle {
            return "QEMU 核心已内置在 App 包中，启动时会自动加载；下方测试仅用于检查。"
        }
        if report.isFileFound {
            return "本机已有 QEMU 核心文件，启动时会自动加载。"
        }
        return "此 App 包不包含 QEMU 核心；在添加兼容核心前无法启动。"
    }

    private var coreExplanationDetail: String {
        if !brand.hasShippedCore {
            return brand.coreUnavailableReason ?? "安装包内置 ARM64 核心（适用于 Android、Linux ARM64、华为、Xubit、GSI 和其他 ARM 客户机）以及 x86_64 核心（适用于 Linux x86 预设、Palm、BlackBerry 和 Windows Phone）。iPhone 使用 S5LBox。"
        }
        if report.isAvailable {
            return "核心已签名并加载。关闭本页面，然后点击“启动”。"
        }
        if report.bridgeReportsCore {
            return "已加载的核心与这部手机不匹配。请停止正在运行的手机；下次启动时会加载正确的核心。"
        }
        if report.foundInBundle {
            return "重签 IPA 时请保留 Frameworks 文件夹，签名工具才会同时为核心签名。"
        }
        return "iOS 不允许 App 下载并加载新的可执行代码。普通安装方式要求核心位于已签名的 App 包内；下方导入仅适用于允许未签名代码的设备，例如 TrollStore。"
    }

    private var expectedFiles: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ePhone 查找的文件")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            ForEach(Array(report.expectedFileNames.indices), id: \.self) { index in
                expectedFileRow(name: report.expectedFileNames[index], index: index)
            }
            Text("\(brand.displayName) 构建使用 \(report.binaryName)。当前 JIT 为\(report.jitEnabled ? "ON" : "OFF")。JIT 开启时，ePhone 会优先尝试 JIT 核心（StikDebug 授权后会在本次会话中复用 JIT 内存）；如果没有可用的 JIT 内存，则回退到解释器核心。JIT 关闭时使用解释器核心。")
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.35))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func expectedFileRow(name: String, index: Int) -> some View {
        HStack(spacing: 7) {
            Text(name)
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundColor(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(index == 0 ? report.jitLabel : "备用")
                .font(.system(size: 7, weight: .heavy, design: .rounded))
                .foregroundColor(.orange.opacity(0.9))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.orange.opacity(0.12)))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(0.04)))
    }

    private var actions: some View {
        VStack(spacing: 9) {
            Button(action: testCore) {
                Label(isTesting ? "正在测试核心…" : "测试核心", systemImage: "bolt.horizontal.circle")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(.black.opacity(isTesting ? 0.6 : 1))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.orange.opacity(isTesting ? 0.5 : 0.9)))
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(isTesting)

            Button(action: { activeSheet = .picker }) {
                Label("添加核心文件（仅 TrollStore）", systemImage: "square.and.arrow.down")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(isTesting)

            HStack(spacing: 9) {
                Button(action: { refresh(); message = nil }) {
                    Label("重新检查", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: { activeSheet = .jit }) {
                    Label("JIT 与签名", systemImage: "bolt.fill")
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

    private var searchPaths: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) { showPaths.toggle() }
            }) {
                HStack(spacing: 5) {
                    Text("ePhone 搜索的文件夹")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.4)
                        .foregroundColor(.white.opacity(0.35))
                    Image(systemName: showPaths ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                }
            }
            .buttonStyle(PlainButtonStyle())

            if showPaths {
                ForEach(report.searchDirectories, id: \.absoluteString) { directory in
                    Text(shortPath(directory.path))
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("说明")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundColor(.white.opacity(0.35))
            note("核心必须面向 arm64 iOS 构建，导出 qemu_main（或 ephone_qemu_main）和 ephone_qemu_copy_frame，并使用与 ePhone 相同的证书签名。缺少画面复制接口的核心会被卸载。")
            note("原版 qemu-ios 构建使用不同的加载接口和库名称；除非加入这些钩子，否则无法加载。")
            note("核心只是 CPU 模拟器，仍需可启动的固件镜像。iPhone 卡片不使用 QEMU，而是运行内置的 S5LBox S5L8900 引擎。")
            note("JIT 开启表示 App 内存在 JIT 核心，并且已附加调试器，或本次会话已有准备好的 JIT 内存区域，此时 ePhone 会加载 JIT 核心。在没有 TXM 的设备上使用 Xcode 或其他调试器时，核心会自行建立可执行映射。在 TXM 设备上，首次 JIT 启动时会通过 universal.js 脚本向 StikDebug 申请可执行内存，之后复用该区域。如果两条路径都失败，ePhone 会改为加载解释器核心。JIT 关闭时使用解释器核心。")
        }
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 3, height: 3)
                .padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.42))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    private func refresh() {
        report = QEMUCoreSupport.report(for: brand, architecture: architecture)
    }

    private func importCore(_ url: URL) {
        do {
            let destination = try QEMUCoreSupport.importCore(from: url, for: brand, architecture: architecture)
            let refreshed = QEMUCoreSupport.report(for: brand, architecture: architecture)
            report = refreshed
            if refreshed.isFileFound {
                message = "已将 \(destination.lastPathComponent) 添加到 ePhone/cores，启动时会自动加载。"
                messageIsError = false
                onCoreLoaded?()
            } else {
                message = "已添加 \(destination.lastPathComponent)，但 ePhone 当前无法使用；需要 \(refreshed.expectedFileName) 或 \(refreshed.fallbackFileName)。"
                messageIsError = true
            }
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    private func testCore() {
        guard !isTesting else { return }
        isTesting = true
        message = "正在测试核心…"
        messageIsError = false
        // Loading a JIT core waits for StikDebug to prepare its 128 MiB region.
        // Keep that off the main thread so the sheet stays responsive.
        let brand = self.brand
        let architecture = self.architecture
        DispatchQueue.global(qos: .userInitiated).async {
            let result = QEMUCoreSupport.loadCore(for: brand, architecture: architecture)
            DispatchQueue.main.async {
                isTesting = false
                message = result.message
                messageIsError = !result.success
                refresh()
                if result.success {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        onCoreLoaded?()
                    }
                }
            }
        }
    }

    private func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}
