//
//  EmulatorScreenView.swift
//  ePhone
//
//  Full screen emulator: device bezel, live framebuffer, HUD and boot log.
//

import SwiftUI
import UIKit

struct EmulatorScreenView: View {
    @StateObject private var engine: QEMUEngineManager
    @StateObject private var gsiDownload = GSIDownloadHandle()
    @Environment(\.presentationMode) private var presentationMode

    @State private var activeSheet: EmulatorSheet?
    @State private var hasGSI: Bool
    @State private var showGSIAlert = false
    @State private var gsiAlertText = ""
    @State private var isImportingGSI = false
    @State private var isDownloadingGSI = false
    @State private var isOnScreen = false

    init(instance: VirtualPhoneInstance) {
        _engine = StateObject(wrappedValue: QEMUEngineManager(instance: instance))
        _hasGSI = State(initialValue: GSIImporter.hasImage(in: instance))
    }

    private var brand: PhoneBrand { engine.instance.brand }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                topBar
                emulatorStage
                bottomBar
            }
        }
        .onAppear {
            isOnScreen = true
            engine.boot()
        }
        .onDisappear {
            isOnScreen = false
            // A local GSI import can run for a long time after the sheet or
            // screen closes. Stop both a download and an unpack/copy so no
            // partial image is attached after the screen is gone.
            if isImportingGSI {
                gsiDownload.cancel()
            }
            engine.powerOff()
        }
        .sheet(item: $activeSheet, onDismiss: { engine.refreshJITStatus() }) { sheet in
            switch sheet {
            case .bootLog:
                BootLogSheet(engine: engine)
            case .jit:
                JITStatusSheet(status: engine.jitStatus, onChange: { _ in engine.refreshJITStatus() })
            case .core:
                CoreSetupSheet(brand: brand, architecture: engine.guestArchitecture) {
                    activeSheet = nil
                    engine.refreshCoreStatus()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if isOnScreen { engine.boot() }
                    }
                }
            case .gsiPicker:
                DocumentPicker(onPick: { url in
                    activeSheet = nil
                    importGSI(url)
                }, onCancel: {
                    activeSheet = nil
                })
            case .gsiURL:
                GSIURLSheet { link in
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        if isOnScreen { downloadAndImportGSI(link) }
                    }
                }
            }
        }
        .alert("系统镜像", isPresented: $showGSIAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(gsiAlertText)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            engine.refreshJITStatus()
        }
    }

    private var background: some View {
        ZStack {
            Color(hex: "05070A")
            RadialGradient(colors: [
                BrandTheme.accent(brand).opacity(0.20),
                Color.clear
            ], center: .top, startRadius: 10, endRadius: 520)
            LinearGradient(colors: [
                Color.clear,
                Color.black.opacity(0.65)
            ], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Image(systemName: "house.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("Home")

            VStack(alignment: .leading, spacing: 2) {
                Text(engine.instance.name)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(stateColor)
                        .frame(width: 6, height: 6)
                    Text(engine.state.label)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.55))
                    Text("· \(engine.instance.presetName)")
                        .font(.system(size: 10, weight: .regular, design: .rounded))
                        .foregroundColor(.white.opacity(0.35))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button(action: { engine.refreshJITStatus(); activeSheet = .jit }) {
                HStack(spacing: 4) {
                    Image(systemName: engine.jitStatus.isActive ? "bolt.fill" : "tortoise.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(engine.jitStatus.badgeText)
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                }
                .foregroundColor(engine.jitStatus.isActive ? .green : .orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(PlainButtonStyle())

            Menu {
                Button(action: { activeSheet = .bootLog }) {
                    Label("启动日志", systemImage: "text.alignleft")
                }
                if brand.isAndroidFamily && engine.manifest.usesAndroidVM {
                    let gsiLocked = isImportingGSI || ephone_qemu_is_running() == 1
                    Button(action: { activeSheet = .gsiPicker }) {
                        Label(hasGSI ? "替换系统镜像( GSI)" : "添加系统镜像( GSI)",
                              systemImage: "internaldrive")
                    }
                    .disabled(gsiLocked)
                    Button(action: { activeSheet = .gsiURL }) {
                        Label("从URL添加系统镜像", systemImage: "link")
                    }
                    .disabled(gsiLocked)
                    Button(action: { openSourcePage(RealSystemsCatalog.hyperOSGSIPage) }) {
                        Label("打开 HyperOS 3 GSI 页面", systemImage: "sparkles")
                    }
                    Button(action: { openSourcePage(RealSystemsCatalog.oneUIGSIPage) }) {
                        Label("打开一个 UI GSI 页面", systemImage: "square.stack.3d.up.fill")
                    }
                }
                Button(action: { activeSheet = .jit }) {
                    Label("JIT 详情", systemImage: "bolt.horizontal")
                }
                Divider()
                Button(action: { restart() }) {
                    Label("Restart", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(isImportingGSI)
                Button(role: .destructive, action: { engine.powerOff() }) {
                    Label("关机", systemImage: "power")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var emulatorStage: some View {
        ZStack(alignment: .top) {
            DeviceBezelView(brand: brand, engine: engine, onButton: { button, isDown in
                engine.send(button: button, isDown: isDown)
            }) {
                EmulatorDisplayView(engine: engine)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            EmulatorHUDPill(engine: engine, onShowJIT: { engine.refreshJITStatus(); activeSheet = .jit })
                .padding(.top, -2)

            if let message = engine.state.errorText {
                bootFailureCard(message)
                    .padding(.horizontal, 22)
                    .frame(maxHeight: .infinity, alignment: .center)
            }

            if isImportingGSI {
                HStack(spacing: 10) {
                    Text("添加系统镜像。 保持ePhone的开放.")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Button("取消") { gsiDownload.cancel() }
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.orange)
                        .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.78)))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var bottomBar: some View {
        let resources = GuestResources.resolve(for: engine.instance)
        return HStack(spacing: 8) {
            infoChip(icon: "memorychip", text: ramLabel(resources.ramMB))
            infoChip(icon: "internaldrive", text: engine.isQuantumOS ? "512MB磁盘" : (engine.isOpenHarmony ? "6个磁盘" : (engine.isWindowsX86 ? "固定 VHD" : (engine.isX86VM ? "VM 磁盘" : "\(engine.instance.storageGB)GB"))))
            infoChip(icon: "cpu", text: (hasGSI || engine.isOpenHarmony) ? "\(resources.cpuCount)核心设备" : engine.guestArchitecture.displayName)
            Spacer(minLength: 4)

            // A failed state can still own a live QEMU machine (for example
            // when an earlier stop timed out), so offer Power Off while the
            // core runs, not only while the UI state is active.
            let coreRunning = engine.state.isActive || ephone_qemu_is_running() == 1
            if coreRunning {
                Button(action: { engine.powerOff() }) {
                    Label("关机", systemImage: "power")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.red.opacity(0.65)))
                }
                .buttonStyle(PlainButtonStyle())
            } else {
                Button(action: { engine.boot() }) {
                    Label("Boot", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(BrandTheme.accent(brand)))
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(engine.state == .preparing || isImportingGSI)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func bootFailureCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.orange)
                Text("已停止启动")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Spacer()
            }
            Text(message)
                .font(.system(size: 11, weight: .regular, design: .rounded))
                .foregroundColor(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
            if let note = engine.manifest.notes.first {
                Text(note)
                    .font(.system(size: 9, weight: .regular, design: .rounded))
                    .foregroundColor(.white.opacity(0.45))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if engine.instance.brand.hasShippedCore {
                    failureButton("核心设置", tint: .orange) { activeSheet = .core }
                }
                failureButton("JIT 状态", tint: .white.opacity(0.8)) { activeSheet = .jit }
                failureButton("Log", tint: .white.opacity(0.8)) { activeSheet = .bootLog }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(hex: "10151C").opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(Color.white.opacity(0.12), lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.5), radius: 18, x: 0, y: 8)
    }

    private func failureButton(_ title: String,
                               tint: Color,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(tint.opacity(0.12)))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var stateColor: Color {
        switch engine.state {
        case .running: return .green
        case .failed: return .red
        case .stopped, .idle: return .gray
        default: return .yellow
        }
    }

    private func ramLabel(_ mb: Int) -> String {
        SystemMetrics.ramText(mb)
    }

    private func infoChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .bold))
            Text(text)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
        }
        .foregroundColor(.white.opacity(0.5))
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.05)))
    }

    private func restart() {
        // Only a stop or preparation already in progress blocks a restart; a
        // second tap while the first wait runs must not start two waits.
        guard isOnScreen, !isImportingGSI, engine.state != .stopping, engine.state != .preparing else { return }
        engine.powerOff()
        // Up to 16 seconds: a core that is still inside qemu_init() stops as
        // soon as init returns and its pending quit is applied.
        waitForStopAndBoot(attemptsLeft: 80)
    }

    /// Waits until the core has really stopped, then boots a fresh core copy.
    private func waitForStopAndBoot(attemptsLeft: Int) {
        guard isOnScreen else { return }
        if engine.state.isActive {
            guard attemptsLeft > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if isOnScreen { waitForStopAndBoot(attemptsLeft: attemptsLeft - 1) }
            }
        } else if engine.state == .stopped || engine.state == .idle {
            engine.boot()
        } else if case .failed = engine.state, ephone_qemu_is_running() == 0 {
            // The previous stop ended in a failed state with no live core.
            // Restart still starts a fresh machine.
            engine.boot()
        }
    }

    /// Opens a vendor source page in Safari.
    private func openSourcePage(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url)
    }

    /// Copies a GSI into the phone and records it as the third disk. The next
    /// boot shows it in the LineageOS boot menu.
    private func importGSI(_ url: URL) {
        guard !isImportingGSI else { return }
        guard !engine.state.isActive, ephone_qemu_is_running() != 1 else {
            gsiAlertText = "先关机 然后添加系统镜像."
            showGSIAlert = true
            return
        }
        isImportingGSI = true
        gsiDownload.beginImport()
        let instance = engine.instance
        // The picker copies the file into the app's tmp folder. When the
        // attach fails before it moves the file, delete that copy so a multi-GB
        // image never stays in the container.
        // Resolve symlinks: picker URLs often use /private/var while
        // NSTemporaryDirectory() starts with /var.
        let temporaryPrefix = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
        let prefix = temporaryPrefix.hasSuffix("/") ? temporaryPrefix : temporaryPrefix + "/"
        let isPickerCopy = url.resolvingSymlinksInPath().path.hasPrefix(prefix)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try GSIImporter.attach(from: url, to: instance,
                                       isCancelled: { gsiDownload.isCancelled })
                DispatchQueue.main.async { finishGSI(nil) }
            } catch {
                if isPickerCopy {
                    try? FileManager.default.removeItem(at: url)
                }
                let cancelled = gsiDownload.isCancelled
                let message = cancelled ? Self.gsiCancelledMessage : error.localizedDescription
                DispatchQueue.main.async { finishGSI(message) }
            }
        }
    }

    /// Message shown when the user cancels a GSI download or local import.
    private static let gsiCancelledMessage = "系统镜像导入被取消。 手机没有换。"

    /// One end for both import paths: close the busy state and show the result.
    private func finishGSI(_ error: String?) {
        isImportingGSI = false
        isDownloadingGSI = false
        gsiDownload.downloader = nil
        if error == nil {
            hasGSI = true
        }
        // A cancelled import can finish after the screen closed; do not show
        // an alert over the library.
        guard isOnScreen else { return }
        gsiAlertText = error ?? gsiReadyMessage
        showGSIAlert = true
    }

    /// Downloads a GSI from a direct link, then attaches it like a local file.
    private func downloadAndImportGSI(_ link: String) {
        guard !isImportingGSI else { return }
        guard !engine.state.isActive, ephone_qemu_is_running() != 1 else {
            gsiAlertText = "先关机 然后添加系统镜像."
            showGSIAlert = true
            return
        }
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        // App Transport Security blocks plain http, so only https links work.
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "https" else {
            gsiAlertText = "粘贴 GSI 文件的完整 https 链接。"
            showGSIAlert = true
            return
        }
        let instance = engine.instance
        // A neutral extension makes GSIImporter read the magic bytes.
        let destination = instance.directoryURL.appendingPathComponent("gsi-download.bin")
        let downloader = FirmwareDownloader()
        gsiDownload.downloader = downloader
        gsiDownload.beginImport()
        isDownloadingGSI = true
        isImportingGSI = true
        DispatchQueue.global(qos: .userInitiated).async {
            let semaphore = DispatchSemaphore(value: 0)
            let stateLock = NSLock()
            var result: Result<URL, Error>?
            var spaceMessage: String?
            var checkedSpace = false
            downloader.download(from: url, to: destination, progress: { _, expected, _ in
                stateLock.lock()
                let shouldCheck = !checkedSpace && expected > 0
                if shouldCheck {
                    checkedSpace = true
                }
                stateLock.unlock()
                guard shouldCheck else { return }
                // Same rule as the local picker path: a compressed archive
                // needs up to three times its size, a raw image needs itself
                // plus a margin, and an old gsi.img stays beside the new one
                // until the manifest is saved.
                let needed = GSIImporter.requiredSpaceBytes(bytes: expected,
                                                            isRawImage: GSIImporter.isRawImage(url),
                                                            existingImageBytes: GSIImporter.existingImageBytes(in: instance))
                if let message = GSIImporter.freeSpaceMessage(needed: needed, at: instance.directoryURL) {
                    stateLock.lock()
                    spaceMessage = message
                    stateLock.unlock()
                    downloader.cancel()
                }
            }, completion: { downloadResult in
                stateLock.lock()
                result = downloadResult
                stateLock.unlock()
                semaphore.signal()
            })
            semaphore.wait()

            stateLock.lock()
            let finalResult = result
            let finalSpaceMessage = spaceMessage
            stateLock.unlock()

            var failure: String?
            var succeeded = false
            switch finalResult {
            case .success(let file):
                do {
                    try GSIImporter.attach(from: file, to: instance,
                                           isCancelled: { gsiDownload.isCancelled })
                    succeeded = true
                } catch {
                    try? FileManager.default.removeItem(at: file)
                    failure = error.localizedDescription
                }
            case .failure(let error):
                try? FileManager.default.removeItem(at: destination)
                failure = finalSpaceMessage ?? error.localizedDescription
            case .none:
                failure = "下载未启动。"
            }
            if !succeeded && gsiDownload.isCancelled {
                failure = Self.gsiCancelledMessage
            }

            DispatchQueue.main.async { finishGSI(failure) }
        }
    }

    private var gsiReadyMessage: String {
        let resolved = GuestResources.resolve(for: engine.instance)
        return "GSI在第三盘. 点击“启动”. 在 LineageOS 启动菜单中,打开设置并设置 SELinux 到 Permissive. 然后打开高级选项并从/dev/block/vdc.中选择 Boot GSI 这种启动使用\(resolved.ramMB)MB的RAM和\(resolved.cpuCount)核心\(resolved.cpuCount == 1 ? "" : "s"). 您可以在设置中更改RAM(内存调优). ePhone在JIT 关闭时使用解释器核心,因此可以慢或停机."
    }
}

// MARK: - GSI URL sheet

/// Holds the active GSI downloader and a cancelled flag for the import in
/// progress, so Cancel stops a download and an unpack, copy or convert.
private final class GSIDownloadHandle: ObservableObject {
    weak var downloader: FirmwareDownloader?
    private let lock = NSLock()
    private var cancelled = false

    /// True after the user cancelled the current import.
    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Starts a new import on the main thread before its work begins.
    func beginImport() {
        lock.lock()
        cancelled = false
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        downloader?.cancel()
    }
}

private struct GSIURLSheet: View {
    @Environment(\.presentationMode) private var presentationMode
    @State private var link = ""
    let onDownload: (String) -> Void

    private var trimmedLink: String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Text("粘贴一个直接的 https 链接到原始 ARM64 GSI。 链接必须指向文件,而不是页面. 在你加电之前先切断手机")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("https://example.com/system.img.xz", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundColor(.white)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                    Text("ePhone下载文件,解包.xz或.zip,并附图作为第三盘. .img,.img.xz和.zip被接受.")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.4))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(action: {
                        onDownload(trimmedLink)
                    }) {
                        Text("下载并添加")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.cyan.opacity(trimmedLink.isEmpty ? 0.35 : 1)))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(trimmedLink.isEmpty)
                }
                .padding(18)
            }
            .navigationTitle("系统镜像URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
    }
}

// MARK: - Boot log

private enum EmulatorSheet: String, Identifiable {
    case bootLog
    case jit
    case core
    case gsiPicker
    case gsiURL

    var id: String { rawValue }
}

struct BootLogSheet: View {
    @ObservedObject var engine: QEMUEngineManager
    @Environment(\.presentationMode) private var presentationMode

    init(engine: QEMUEngineManager) {
        _engine = ObservedObject(wrappedValue: engine)
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if engine.logLines.isEmpty {
                            Text("还没有日志")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.white.opacity(0.4))
                        } else {
                            ForEach(Array(engine.logLines.indices), id: \.self) { index in
                                Text(engine.logLines[index])
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            }
            .navigationTitle("启动日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Copy") {
                        UIPasteboard.general.string = engine.logText
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
