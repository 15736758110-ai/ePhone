//
//  SettingsView.swift
//  ePhone
//
//  Native Settings tab: this iPhone's facts, RAM tuning, JIT and signing
//  status, storage and credits. Uses only system SwiftUI components.
//

import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: LibraryStore

    @State private var jitStatus = JITDetector.current()
    @State private var profile = DeviceProfile.current()
    @State private var optimizeMessage: String?
    @State private var optimizeFailed = false
    @State private var coreTarget = CoreSetupTarget(brand: .linux, architecture: .aarch64, installed: QEMUCoreSupport.hasAnyCore())
    @State private var storage = StorageSummary()
    @State private var activeSheet: SettingsSheet?

    private let docsURL = URL(string: "https://ephone-ios.github.io/ePhone/")!
    private let discordURL = URL(string: "https://discord.gg/W5KYmvntRf")!

    var body: some View {
        NavigationView {
            List {
                myIPhoneSection
                ramSection
                jitSection
                storageSection
                communitySection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .onAppear { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                refresh()
            }
            .sheet(item: $activeSheet, onDismiss: { refresh() }) { sheet in
                switch sheet {
                case .jit:
                    JITStatusSheet(status: jitStatus, coreTarget: coreTarget, onChange: { _ in refresh() })
                case .core:
                    CoreSetupSheet(brand: coreTarget.brand, architecture: coreTarget.architecture) {
                        refresh()
                    }
                case .phoneChecks:
                    DeviceOptimizerSheet(store: store)
                case .ram(let instance):
                    PhoneResourcesSheet(instance: instance, store: store)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - My iPhone

    private var myIPhoneSection: some View {
        Section {
            InfoRow(title: "型号", value: profile.modelName)
            InfoRow(title: "芯片", value: profile.chipName ?? "不在 ePhone 支持列表中")
            InfoRow(title: "iOS 系统", value: profile.systemVersion)
            InfoRow(title: "CPU", value: "\(profile.cpuCores) 个核心")
            InfoRow(title: "内存", value: SystemMetrics.memoryText(profile.deviceMemoryMB))
            InfoRow(title: "可供 ePhone 使用",
                    value: profile.availableToAppMB > 0 ? SystemMetrics.memoryText(profile.availableToAppMB) : "未报告")
            InfoRow(title: "客户机安全内存", value: SystemMetrics.ramText(max(256, GuestResources.headroomAvailableMB())))
        } header: {
            Text("本机 iPhone")
        } footer: {
            Text("打开设置时会读取本机信息。客户机安全内存是扣除 QEMU 和 ePhone 自身占用后，仍可分配给虚拟机的内存空间。")
        }
    }

    // MARK: - RAM tuning

    private var ramSection: some View {
        Section {
            if store.instances.isEmpty {
                Text("还没有手机。每部新手机都会先使用本机推荐内存。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(store.instances) { instance in
                    ramRow(instance)
                }
                Button(action: optimiseAll) {
                    Label("一键优化全部手机", systemImage: "wand.and.stars")
                }
            }
            if let message = optimizeMessage {
                Label(message, systemImage: optimizeFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundColor(optimizeFailed ? .orange : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: { activeSheet = .phoneChecks }) {
                Label("设备检查与建议", systemImage: "iphone")
            }
        } header: {
            Text("内存调优")
        } footer: {
            Text("推荐内存根据本机可用内存空间计算。“一键优化全部手机”会把每部 QEMU 手机都设置为本机推荐值；内存固定的 iPhone 3G 会跳过。")
        }
    }

    private func ramRow(_ instance: VirtualPhoneInstance) -> some View {
        let manifest = DeviceManifest.load(from: instance.directoryURL)
        let plainFiles = manifest?.guestProfile == "plainfiles"
        let fixedIPhone = instance.brand == .iphone
        let limits = GuestResources.ramLimits(brand: instance.brand,
                                              manifest: manifest,
                                              gsiAttached: GSIImporter.isGSIPhone(instance))
        let recommended = profile.recommendedRAM(for: limits)
        let detail: String
        let color: Color
        if plainFiles {
            detail = "普通文件 · 无 QEMU 启动盘"
            color = .secondary
        } else if fixedIPhone {
            detail = "固定 \(SystemMetrics.ramText(limits.maximumMB)) · S5LBox 引擎"
            color = .secondary
        } else {
            detail = "已保存 \(SystemMetrics.ramText(instance.ramMB)) · 推荐 \(SystemMetrics.ramText(recommended))"
            color = instance.ramMB == recommended ? .green : .orange
        }
        return Button(action: {
            guard !plainFiles, !fixedIPhone else { return }
            activeSheet = .ram(instance)
        }) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(instance.name)
                        .font(.body)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(color)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if !plainFiles && !fixedIPhone {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.gray.opacity(0.6))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(plainFiles || fixedIPhone)
        .accessibilityLabel(plainFiles ? "\(instance.name)，普通文件，不使用内存设置" : (fixedIPhone ? "\(instance.name)，固定内存" : "调整 \(instance.name) 的内存"))
    }

    private func optimiseAll() {
        let fresh = DeviceProfile.current()
        profile = fresh
        let summary = store.optimiseRAM(using: fresh)
        var parts: [String] = []
        if summary.updated > 0 {
            parts.append("已更新 \(summary.updated) 部手机")
        }
        if summary.unchanged > 0 {
            parts.append("\(summary.unchanged) 已处于推荐内存")
        }
        if summary.skipped > 0 {
            parts.append("已跳过 \(summary.skipped) 部固定内存手机")
        }
        if summary.failed > 0 {
            parts.append("无法保存 \(summary.failed)")
        }
        var text = parts.isEmpty ? "没有更改。" : parts.joined(separator: ", ") + "."
        if summary.failed > 0, let error = summary.firstError {
            text += " \(error)"
        }
        optimizeFailed = summary.failed > 0
        optimizeMessage = text
    }

    // MARK: - JIT and signing

    private var jitSection: some View {
        Section {
            InfoRow(title: "JIT",
                    value: jitStatus.badgeText,
                    valueColor: jitStatus.isActive ? .green : .orange)
            InfoRow(title: "调试器", value: jitStatus.isDebugged ? "已附加" : "未附加")
            InfoRow(title: "此构建包含 JIT 核心", value: jitStatus.hasJITCore ? "是" : "否")
            InfoRow(title: "get-task-allow",
                    value: jitStatus.signing.getTaskAllow.label,
                    valueColor: jitStatus.signing.getTaskAllow == .present ? .green : .orange)
            InfoRow(title: "描述文件", value: jitStatus.signing.profileSummary)
            InfoRow(title: "模拟器核心",
                    value: coreTarget.installed ? "已安装" : "缺失",
                    valueColor: coreTarget.installed ? .green : .orange)
            Button(action: { activeSheet = .jit }) {
                Label("JIT 与签名详情", systemImage: "bolt.horizontal")
            }
            Button(action: { activeSheet = .core }) {
                Label("核心设置", systemImage: "cpu")
            }
        } header: {
            Text("JIT 与签名")
        } footer: {
            Text(jitStatus.subtitleText)
        }
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section {
            InfoRow(title: "可用空间", value: spaceText(storage.freeBytes))
            InfoRow(title: "总容量", value: spaceText(storage.totalBytes))
            InfoRow(title: "ePhone 数据",
                    value: storage.dataBytes.map { dataText($0) } ?? "计算中…")
            InfoRow(title: "手机", value: "\(store.instances.count)")
        } header: {
            Text("存储空间")
        } footer: {
            Text("ePhone 数据指 Documents/ePhones 中各手机文件夹占用的空间。")
        }
    }

    // MARK: - Community

    private var communitySection: some View {
        Section {
            Link(destination: discordURL) {
                Label("加入 Discord 服务器", systemImage: "bubble.left.and.bubble.right")
            }
        } header: {
            Text("社区")
        } footer: {
            Text("可在 ePhone 的 Discord 服务器获取帮助、反馈问题、提出新功能建议，并第一时间了解更新。")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            NavigationLink(destination: CreditsView()) {
                Label("致谢与许可", systemImage: "doc.text")
            }
            Link(destination: docsURL) {
                Label("文档与帮助", systemImage: "book")
            }
            InfoRow(title: "版本", value: versionText)
        } header: {
            Text("关于")
        }
    }

    private var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.2.6"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    private func refresh() {
        // Pick up a JIT core copied into the app's folder in Files.
        ephone_qemu_reset_jit_probe()
        jitStatus = JITDetector.current()
        profile = DeviceProfile.current()
        coreTarget = QEMUCoreSupport.setupTarget(for: store.instances)
        refreshStorage()
    }

    private func refreshStorage() {
        storage = StorageSummary(freeBytes: AppPaths.freeSpaceBytes(),
                                 totalBytes: AppPaths.totalSpaceBytes(),
                                 dataBytes: nil)
        DispatchQueue.global(qos: .utility).async {
            let used = SettingsView.phoneDataBytes()
            DispatchQueue.main.async {
                storage.dataBytes = used
            }
        }
    }

    /// Allocated size of the phone folders, counted file by file.
    private static func phoneDataBytes() -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: AppPaths.ephonesRoot,
                                                              includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            let size = values.fileAllocatedSize ?? values.fileSize ?? 0
            let (sum, overflow) = total.addingReportingOverflow(Int64(size))
            total = overflow ? Int64.max : sum
        }
        return total
    }

    private func spaceText(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "未报告" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func dataText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}

// MARK: - Shared row

private struct InfoRow: View {
    let title: String
    let value: String
    var valueColor: Color = .secondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .foregroundColor(.primary)
            Spacer(minLength: 8)
            Text(value)
                .foregroundColor(valueColor)
                .multilineTextAlignment(.trailing)
        }
        .font(.body)
    }
}

private struct StorageSummary {
    var freeBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var dataBytes: Int64?
}

private enum SettingsSheet: Identifiable {
    case jit
    case core
    case phoneChecks
    case ram(VirtualPhoneInstance)

    var id: String {
        switch self {
        case .jit: return "jit"
        case .core: return "core"
        case .phoneChecks: return "phoneChecks"
        case .ram(let instance): return "ram-\(instance.id.uuidString)"
        }
    }
}

// MARK: - Credits

struct CreditsView: View {
    private let creditsURL = URL(string: "https://ephone-ios.github.io/ePhone/credits/")!

    var body: some View {
        List {
            Section {
                Text("ePhone 是一款原生 SwiftUI 应用，通过 QEMU 运行多种手机系统，并通过 S5LBox S5L8900 引擎运行经典 iPhone 系统。")
                    .font(.subheadline)
            } header: {
                Text("ePhone")
            }

            Section {
                creditRow("QEMU", "虚拟CPU,内存,装置和磁盘模拟在引擎内部. GPL -2.0 - 或-later. .")
                creditRow("UTM", "QEMU10.0.12源头和共享图书馆建设补丁. GPL -2.0 - 或-later. .")
                creditRow("Husk", "QEMU的iOS跨编译配方及其依赖.")
                creditRow("ePhone适配器", "入口,帧缓冲器,触觉,键,退出和JIT钩. GPL -2.0 - 或-later. .")
                creditRow("S5L 盒引擎", "S5L8900模拟器核心,ARMv6CPU,iPhone OS 3 启动路径和iPhone瓦的可书写磁盘构建器. 麻省理工学院,J0shua -Syson。")
                creditRow("ePhone ARMv6 引擎", "原CPU,装置,试验ROM和发动机/.试验")
            } header: {
                Text("模拟器引擎")
            }

            Section {
                creditRow("EDK2 / AAVMF 设备", "应用程序中的ARM64UEFI固件. BSD-2-Clause-Patent.")
                creditRow("海BIOS和QEMU选项ROM", "X86BIOS, VGA和网络ROM在pcbios/.")
                creditRow("SWCompress 4.8.6和BitByteData 2.0.4", "ZIP和XZ提取和比特级读取. 麻省理工学院,由蒂莫菲·索隆科著.")
                creditRow("StikDebug", "在支持的iOS版本上授予JIT内存的可选帮助器.")
                creditRow("Xubit / QuantumOS", "该项目自己的免费手机系统GPL-3.0-or-later. 它使用Debian的ARM64内核和BusyBox(GPL-2.0).")
            } header: {
                Text("固件与工具")
            }

            Section {
                Text("手机系统镜像没有捆绑。 每个预设从图像页面上命名的源头下载其图像,所有者的条款适用. ePhone不隶属于苹果或目录中的手机品牌. iPhone,iPad,iOS和App Store是苹果公司的商标.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Link(destination: creditsURL) {
                    Label("查看完整致谢与许可", systemImage: "safari")
                }
            } header: {
                Text("镜像与商标")
            } footer: {
                Text("QEMU和ePhone适配器为GPL-2.0-或-later. 如果您共享IPA, 请保留许可证和来源通知。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("致谢")
    }

    private func creditRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body)
            Text(detail)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}
