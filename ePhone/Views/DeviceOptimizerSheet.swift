//
//  DeviceOptimizerSheet.swift
//  ePhone
//
//  Shows this iPhone's model, CPU and memory, and sets recommended guest RAM
//  for every phone in the library.
//

import SwiftUI

struct DeviceOptimizerSheet: View {
    @ObservedObject var store: LibraryStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var profile = DeviceProfile.current()
    @State private var resultMessage: String?
    @State private var resultFailed = false

    private let accent = BrandTheme.accent(.android)

    private struct Recommendation: Identifiable {
        let id: String
        let name: String
        let detail: String
        let brand: PhoneBrand
        let presetID: String?
        let guestProfile: String?
        let gsiAttached: Bool
    }

    private let recommendations: [Recommendation] = [
        Recommendation(id: "quantumos", name: "Xubit · QuantumOS", detail: "自带内核",
                       brand: .quantumOS, presetID: FirmwareCatalog.quantumOS.id, guestProfile: "quantumos", gsiAttached: false),
        Recommendation(id: "lineage", name: "像素 − 线程 24", detail: "Android 虚拟机",
                       brand: .android, presetID: FirmwareCatalog.androidLineageVM.id, guestProfile: nil, gsiAttached: false),
        Recommendation(id: "gsi", name: "厂商 GSI", detail: "HyperOS, One UI, OxygenOS 软件",
                       brand: .android, presetID: nil, guestProfile: nil, gsiAttached: true),
        Recommendation(id: "openharmony", name: "Huawei · OpenHarmony 7.0", detail: "上游 QEMU 镜像",
                       brand: .huawei, presetID: FirmwareCatalog.openHarmonyID, guestProfile: "openharmony", gsiAttached: false),
        Recommendation(id: "windows-x86", name: "Windows Phone − x86", detail: "Windows 10 Mobile 14393",
                       brand: .windowsPhone, presetID: FirmwareCatalog.windowsPhoneX86ID, guestProfile: "windows-x86", gsiAttached: false),
        Recommendation(id: "ubuntu-touch", name: "Linux – Ubuntu 触摸器", detail: "x86-64 QEMU 镜像",
                       brand: .linux, presetID: FirmwareCatalog.ubuntuTouchID, guestProfile: "x86-vm", gsiAttached: false),
        Recommendation(id: "luneos", name: "棕榈 · LuneOS", detail: "x86-64 模拟器磁盘",
                       brand: .palm, presetID: FirmwareCatalog.palmLuneOSID, guestProfile: "x86-vm", gsiAttached: false),
        Recommendation(id: "blackberry10", name: "BlackBerry 10 模拟器", detail: "x86 虚拟机磁盘",
                       brand: .blackberry, presetID: FirmwareCatalog.blackberry10ID, guestProfile: "x86-vm", gsiAttached: false),
        Recommendation(id: "alcatel", name: "阿尔卡特-火狐OS 1.3", detail: "原厂固件，QEMU ARM",
                       brand: .alcatel, presetID: FirmwareCatalog.alcatelFirefoxOSID, guestProfile: nil, gsiAttached: false),
        Recommendation(id: "amazon", name: "亚马逊-Fire OS 8", detail: "Fire HD 10 更新包，QEMU ARM",
                       brand: .amazon, presetID: FirmwareCatalog.amazonFireOSID, guestProfile: nil, gsiAttached: false)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        factsCard
                        recommendationsCard
                        phonesCard
                        applyCard
                        Text("推荐值根据 iOS 报告的内存和各机型经过测试的默认值计算，可降低因内存不足被系统停止的风险，但不能保证 iOS 绝不会停止 App。启动前关闭其他 App 可释放更多内存。")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.35))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("我的 iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                        .font(.system(size: 15, weight: .bold))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
        .onAppear { profile = DeviceProfile.current() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(profile.modelName)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text([profile.chipName, "iOS \(profile.systemVersion)"].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.5))
            Text("每次打开本页面时，ePhone 都会读取本机信息。")
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.35))
        }
    }

    private var factsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本机信息")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.6)
                .foregroundColor(.white.opacity(0.4))
            factRow("型号", profile.modelName)
            factRow("设备标识", profile.modelIdentifier)
            factRow("芯片", profile.chipName ?? "不在 ePhone 支持列表中")
            factRow("CPU", "\(profile.cpuCores)核心设备")
            factRow("iPhone 内存", SystemMetrics.memoryText(profile.deviceMemoryMB))
            factRow("当前可供 ePhone 使用", profile.availableToAppMB > 0 ? SystemMetrics.memoryText(profile.availableToAppMB) : "iOS 未报告")
            factRow("当前客户机安全内存", SystemMetrics.ramText(max(256, GuestResources.headroomAvailableMB())))
            factRow("iOS 版本", profile.systemVersion)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    private var recommendationsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("本机推荐配置")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.6)
                .foregroundColor(.white.opacity(0.4))
            ForEach(recommendations) { item in
                recommendationRow(item)
                if item.id != recommendations.last?.id {
                    Divider().background(Color.white.opacity(0.06))
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    private func recommendationRow(_ item: Recommendation) -> some View {
        let limits = GuestResources.ramLimits(brand: item.brand,
                                              presetID: item.presetID,
                                              gsiAttached: item.gsiAttached)
        let requested = GuestResources.requestedCoreCount(brand: item.brand,
                                                         guestProfile: item.guestProfile,
                                                         usesAndroidVM: item.brand.isAndroidFamily,
                                                         gsiAttached: item.gsiAttached)
        let ram = profile.recommendedRAM(for: limits)
        let cores = profile.recommendedCores(requested)
        return VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
            Text("\(SystemMetrics.ramText(ram)) 内存 · \(cores) 个核心 · 范围 \(SystemMetrics.ramText(limits.minimumMB))–\(SystemMetrics.ramText(limits.maximumMB))")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(accent)
            Text(item.detail)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.4))
        }
    }

    /// Shows each phone in the library with its stored RAM, what QEMU
    /// receives on the next boot, and the recommendation for this iPhone, so
    /// the user can see whether optimisation took effect.
    private var phonesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("我的手机")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.6)
                .foregroundColor(.white.opacity(0.4))
            if store.instances.isEmpty {
                Text("还没有手机。")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.5))
            } else {
                ForEach(store.instances) { instance in
                    phoneRow(instance)
                    if instance.id != store.instances.last?.id {
                        Divider().background(Color.white.opacity(0.06))
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    private func phoneRow(_ instance: VirtualPhoneInstance) -> some View {
        let manifest = DeviceManifest.load(from: instance.directoryURL)
        let plainFiles = manifest?.guestProfile == "plainfiles"
        let fixedIPhone = instance.brand == .iphone
        let limits = GuestResources.ramLimits(brand: instance.brand,
                                              manifest: manifest,
                                              gsiAttached: GSIImporter.isGSIPhone(instance))
        let recommended = profile.recommendedRAM(for: limits)
        let resolved = GuestResources.resolve(for: instance, manifest: manifest)
        return VStack(alignment: .leading, spacing: 2) {
            Text(instance.name)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
            if plainFiles {
                Text("普通文件 · 无 QEMU 启动盘 · 不使用内存")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.45))
            } else if fixedIPhone {
                Text("固定 128 MB · S5LBox 引擎 · 优化时跳过")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.45))
            } else {
                Text("已保存 \(SystemMetrics.ramText(instance.ramMB)) · QEMU 当前获得 \(SystemMetrics.ramText(resolved.ramMB)) · 推荐 \(SystemMetrics.ramText(recommended))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(instance.ramMB == recommended ? accent : .orange.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                if resolved.ramMB != instance.ramMB {
                    Text("启动时 ePhone 将使用 \(SystemMetrics.ramText(resolved.ramMB))，而不是已保存的 \(SystemMetrics.ramText(instance.ramMB))（受描述文件限制和 iOS 可用内存影响）。")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.4))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var applyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.instances.isEmpty {
                Text("还没有手机。每部新手机都会先使用本机推荐内存。")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Button(action: applyToAll) {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 12, weight: .bold))
                        Text("优化全部手机（\(store.instances.count)）")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(accent))
                }
                .buttonStyle(PlainButtonStyle())
                Text("为资料库中的每部 QEMU 手机设置推荐内存；仅跳过内存固定的 iPhone 3G。")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let resultMessage = resultMessage {
                Label(resultMessage, systemImage: resultFailed ? "exclamationmark.triangle.fill" : "checkmark.circle")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(resultFailed ? .orange.opacity(0.9) : .green.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    private func applyToAll() {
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
        resultFailed = summary.failed > 0
        resultMessage = text
    }

    private func factRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.6))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.trailing)
        }
    }

}
