//
//  LibraryView.swift
//  ePhone
//
//  Native home screen: the phone library in a grouped list with native
//  navigation, status rows and boot controls.
//

import SwiftUI
import UIKit
import ImageIO

struct HomeLibraryView: View {
    @ObservedObject var store: LibraryStore

    @State private var activeSheet: LibrarySheet?
    @State private var bootTarget: VirtualPhoneInstance?
    @State private var activeAlert: LibraryAlert?
    @State private var jitStatus = JITDetector.current()
    @State private var coreInstalled = QEMUCoreSupport.hasAnyCore()
    @State private var coreSetupBrand: PhoneBrand = .android
    @State private var coreSetupArchitecture: PhoneArchitecture = .aarch64

    private let docsURL = URL(string: "https://ephone-ios.github.io/ePhone/")!
    private let discordURL = URL(string: "https://discord.gg/W5KYmvntRf")!

    var body: some View {
        NavigationView {
            List {
                if !coreInstalled {
                    Section {
                        Button(action: {
                            refreshRuntimeState()
                            activeSheet = .core
                        }) {
                            statusRow(icon: "cpu",
                                      tint: .orange,
                                      title: "模拟核心缺失",
                                      subtitle: "这个应用程序没有这个手机的引擎.")
                        }
                        .buttonStyle(.plain)
                    }
                }

                statusSection

                if let notice = store.autotuneNotice {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "wand.and.stars")
                                .foregroundColor(.green)
                            Text(notice)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                            Spacer(minLength: 4)
                            Button(action: { store.dismissAutotuneNotice() }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dismiss")
                        }
                    }
                }

                phonesSection

                Section {
                    Link(destination: docsURL) {
                        Label("医生和手机记录", systemImage: "book")
                    }
                    Link(destination: discordURL) {
                        Label("Discord: 支持和更新", systemImage: "bubble.left.and.bubble.right")
                    }
                } footer: {
                    Text("每个系统的设置步骤、存储需要和注释都在文档中。 获取帮助,报告错误,询问特性,并首先在Discord上听到更新.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("ePhone")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { activeSheet = .create }) {
                        Label("新建ePhone", systemImage: "plus")
                    }
                    .accessibilityLabel("新建ePhone")
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            store.reload()
            store.applyRecommendedRAMOnce()
            refreshRuntimeState()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            refreshRuntimeState()
        }
        .sheet(item: $activeSheet, onDismiss: { store.reload(); refreshRuntimeState() }) { sheet in
            switch sheet {
            case .create:
                CreatePhoneSheetView(store: store)
            case .jit:
                JITStatusSheet(status: jitStatus,
                               coreTarget: CoreSetupTarget(brand: coreSetupBrand,
                                                           architecture: coreSetupArchitecture,
                                                           installed: coreInstalled),
                               onChange: { jitStatus = $0 })
            case .core:
                CoreSetupSheet(brand: coreSetupBrand, architecture: coreSetupArchitecture) {
                    refreshRuntimeState()
                }
            case .ram(let instance):
                PhoneResourcesSheet(instance: instance, store: store)
            case .device:
                DeviceOptimizerSheet(store: store)
            }
        }
        .fullScreenCover(item: $bootTarget, onDismiss: { store.reload(); refreshRuntimeState() }) { instance in
            if instance.brand == .iphone {
                IPhoneScreenView(instance: instance)
            } else {
                EmulatorScreenView(instance: instance)
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .delete(let instance):
                return Alert(title: Text("删除 \(instance.name)？"),
                             message: Text("这将删除设备文件夹、其磁盘和快照。 这一点是无法消除的。"),
                             primaryButton: .destructive(Text("Delete")) {
                                 delete(instance)
                             },
                             secondaryButton: .cancel())
            case .message(let title, let message):
                return Alert(title: Text(title),
                             message: Text(message),
                             dismissButton: .default(Text("OK")))
            }
        }
    }

    private var deviceProfile: DeviceProfile {
        DeviceProfile.current()
    }

    private var statusSection: some View {
        Section {
            Button(action: { activeSheet = .jit }) {
                statusRow(icon: jitStatus.isActive ? "bolt.fill" : "tortoise.fill",
                          tint: jitStatus.isActive ? .green : .orange,
                          title: jitStatus.badgeText,
                          subtitle: jitStatus.subtitleText)
            }
            .buttonStyle(.plain)

            Button(action: { activeSheet = .device }) {
                statusRow(icon: "iphone",
                          tint: BrandTheme.accent(.android),
                          title: deviceProfile.modelName,
                          subtitle: "\(deviceProfile.cpuCores)CPU核 →\(SystemMetrics.memoryText(deviceProfile.deviceMemoryMB))RAM")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("此 iPhone 设备检查")
        } header: {
            Text("本机 iPhone")
        }
    }

    private func statusRow(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundColor(tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.gray.opacity(0.6))
        }
        .contentShape(Rectangle())
    }

    private var phonesSection: some View {
        Section {
            if store.instances.isEmpty {
                emptyState
            } else {
                ForEach(store.instances) { instance in
                    DeviceLibraryRow(instance: instance,
                                     isCloning: store.cloningSourceIDs.contains(instance.id),
                                     onBoot: { bootTarget = instance },
                                     onRAM: { activeSheet = .ram(instance) },
                                     onClone: { clone(instance) },
                                     onDelete: { requestDelete(instance) })
                }
            }
        } header: {
            HStack {
                Text("手机")
                Spacer()
                if !store.instances.isEmpty {
                    Text("\(store.instances.count)")
                }
            }
        } footer: {
            if !store.instances.isEmpty {
                Text("点击“启动”启动手机。 为RAM刷一行或长按,克隆并删除.")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "iphone")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary)
            Text("还没有ePhone")
                .font(.headline)
                Text("在一次点击里创建一个手机。 Xubit, Linux, Pixel, Galaxy, Redmi, OnePlus, OPPO, Tecno, Infinix, Mate, Palm, Alcatel, BlackBerry, Windows Phone, Amazon和iPhone 各自从自己引擎上的预设和启动装置安装.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button(action: { activeSheet = .create }) {
                Label("创建您的第一个ePhone", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .listRowBackground(Color.clear)
    }

    private func refreshRuntimeState() {
        // Pick up a JIT core copied into the app's folder in Files.
        ephone_qemu_reset_jit_probe()
        jitStatus = JITDetector.current()
        // One helper owns the target and status for the banner and Settings.
        let target = QEMUCoreSupport.setupTarget(for: store.instances)
        coreSetupBrand = target.brand
        coreSetupArchitecture = target.architecture
        // The helper reports an iPhone-only library as ready, because it runs
        // on S5LBox and never needs the QEMU core.
        coreInstalled = target.installed
    }

    private func clone(_ instance: VirtualPhoneInstance) {
        // The store copies the folder on a background queue and adds the
        // clone to `instances` on the main thread when the copy is done. The
        // row disables Clone while its id is in cloningSourceIDs.
        store.clone(instance) { success in
            refreshRuntimeState()
            guard !success else { return }
            let detail = store.lastError ?? "无法复制手机。"
            // Let the menu or swipe action close before the alert is shown.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                activeAlert = .message(title: "无法复制\(instance.name)", message: detail)
            }
        }
    }

    /// Opens the delete confirmation after the tapped menu or context menu has
    /// closed. Presenting an alert in the same frame as a menu action can drop
    /// it, which made Delete do nothing.
    private func requestDelete(_ instance: VirtualPhoneInstance) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            activeAlert = .delete(instance)
        }
    }

    private func delete(_ instance: VirtualPhoneInstance) {
        if store.delete(instance) {
            refreshRuntimeState()
            return
        }
        let detail = store.lastError ?? "设备文件夹无法移除。"
        // The alert binding is cleared while the confirmation alert dismisses,
        // so present the error after that alert has closed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            activeAlert = .message(title: "无法删除\(instance.name)",
                                   message: "\(detail)\n\n. 确保没有手机运行,然后再试一次。")
        }
    }
}

/// One alert presenter for the library. A single `.alert(item:)` serves both
/// the delete confirmation and error messages, so one alert cannot shadow the
/// other (two alert modifiers on the same view caused Delete to do nothing).
enum LibraryAlert: Identifiable {
    case delete(VirtualPhoneInstance)
    case message(title: String, message: String)

    var id: String {
        switch self {
        case .delete(let instance):
            return "delete-\(instance.id.uuidString)"
        case .message(let title, let message):
            return "message-\(title)-\(message)"
        }
    }
}

private enum LibrarySheet: Identifiable {
    case create
    case jit
    case core
    case ram(VirtualPhoneInstance)
    case device

    var id: String {
        switch self {
        case .create: return "create"
        case .jit: return "jit"
        case .core: return "core"
        case .ram(let instance): return "ram-\(instance.id.uuidString)"
        case .device: return "device"
        }
    }
}

// MARK: - Device row

/// One phone in the native library list: a small screen preview, the phone
/// details and a Boot button. RAM, clone and delete live in the swipe actions
/// and the long-press menu.
struct DeviceLibraryRow: View {
    let instance: VirtualPhoneInstance
    /// True while a clone of this phone is being copied.
    var isCloning: Bool = false
    let onBoot: () -> Void
    let onRAM: () -> Void
    let onClone: () -> Void
    let onDelete: () -> Void

    @State private var thumbnail: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            preview

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(instance.name)
                        .font(.headline)
                        .lineLimit(1)
                    if !instance.isProvisioned {
                        Text("Setup")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.orange)
                    }
                }
                Text("\(instance.brand.displayName) · \(instance.presetName)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Text(instance.resourceSummary)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onBoot) {
                Label("Boot", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(BrandTheme.accent(instance.brand)))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("启动\(instance.name)")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button(action: { afterMenuDismiss(onBoot) }) {
                Label("Boot", systemImage: "play.fill")
            }
            Button(action: { afterMenuDismiss(onRAM) }) {
                Label("更改RAM", systemImage: "memorychip")
            }
            Button(action: onClone) {
                Label(isCloning ? "正在克隆…" : "Clone", systemImage: "plus.square.on.square")
            }
            .disabled(isCloning)
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
            Button(action: onClone) {
                Label(isCloning ? "正在克隆…" : "Clone", systemImage: "plus.square.on.square")
            }
            .disabled(isCloning)
            Button(action: onRAM) {
                Label("RAM", systemImage: "memorychip")
            }
        }
        .onAppear { loadThumbnail() }
        .onReceive(NotificationCenter.default.publisher(for: .ePhoneThumbnailUpdated)) { _ in
            loadThumbnail()
        }
    }

    /// Sheets presented in the same frame as a context-menu tap can be
    /// dropped; wait for the menu to close first.
    private func afterMenuDismiss(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: action)
    }

    /// Downsample off the main thread so a full-size snapshot never stalls
    /// scrolling or stays decoded in memory.
    private func loadThumbnail() {
        let url = instance.snapshotThumbnailURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 180,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return
            }
            let thumbnail = UIImage(cgImage: image)
            DispatchQueue.main.async {
                self.thumbnail = thumbnail
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(BrandTheme.wallpaper(instance.brand))
            if let thumbnail = thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: instance.brand.symbolName)
                    .font(.title3)
                    .foregroundColor(.white.opacity(0.9))
            }
        }
        .frame(width: 42, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 0.6)
        )
        .accessibilityHidden(true)
    }
}
