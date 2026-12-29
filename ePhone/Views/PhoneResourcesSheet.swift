//
//  HomeLibraryView.swift
//  ePhone
//
//  RAM editor sheet for an existing phone.
//

import SwiftUI
import UIKit

// MARK: - RAM editor

/// Changes the guest RAM of an existing phone. Every profile reads the stored
/// value through GuestResources, so the change applies to the next boot.
struct PhoneResourcesSheet: View {
    let instance: VirtualPhoneInstance
    @ObservedObject var store: LibraryStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var ramMB: Int
    @State private var saveError: String?
    private let limits: GuestRAMLimits
    private let manifest: DeviceManifest?
    private let accent: Color

    init(instance: VirtualPhoneInstance, store: LibraryStore) {
        self.instance = instance
        _store = ObservedObject(wrappedValue: store)
        let loaded = DeviceManifest.load(from: instance.directoryURL)
        let limits = GuestResources.ramLimits(brand: instance.brand,
                                              manifest: loaded,
                                              gsiAttached: GSIImporter.isGSIPhone(instance))
        self.manifest = loaded
        self.limits = limits
        self.accent = BrandTheme.accent(instance.brand)
        _ramMB = State(initialValue: min(max(instance.ramMB, limits.minimumMB), limits.maximumMB))
    }

    private var clampedRAM: Int {
        min(max(ramMB, limits.minimumMB), limits.maximumMB)
    }

    private var previewResources: GuestResources {
        var preview = instance
        preview.ramMB = clampedRAM
        return GuestResources.resolve(for: preview, manifest: manifest)
    }

    private var isPlainFiles: Bool {
        manifest?.guestProfile == "plainfiles"
    }

    private var isIPhone: Bool {
        instance.brand == .iphone
    }

    private var recommendedRAM: Int {
        DeviceProfile.current().recommendedRAM(for: limits)
    }

    /// Guest memory available right now after the 512 MB iOS overhead,
    /// rounded down to 256 MB, the same cap GuestResources applies.
    private var headroomCapMB: Int {
        max(256, min(limits.maximumMB, GuestResources.headroomAvailableMB()))
    }

    private var deviceProfile: DeviceProfile {
        DeviceProfile.current()
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(hex: "07090C").ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(instance.name)
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                            Text(instance.presetName)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(.white.opacity(0.45))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("客户机内存")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.85))
                                Spacer()
                                Text(SystemMetrics.ramText(clampedRAM))
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundColor(accent)
                            }
                            if isPlainFiles || limits.minimumMB >= limits.maximumMB {
                                Text(isPlainFiles
                                     ? "普通文件：这部手机没有 QEMU 启动盘，因此不能设置客户机内存。"
                                     : (isIPhone
                                        ? "固定为 128 MB：iPhone OS 3 运行在 S5LBox S5L8900 机型上，该芯片只有 128 MB 内存。"
                                        : "固定为 \(SystemMetrics.ramText(limits.maximumMB))：当前 iOS 可用内存空间不支持其他数值。"))
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.6))
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Slider(value: Binding<Double>(get: { Double(clampedRAM) },
                                                              set: { ramMB = min(max(Int($0), limits.minimumMB), limits.maximumMB) }),
                                       in: Double(limits.minimumMB)...Double(limits.maximumMB),
                                       step: 256)
                                    .accentColor(accent)
                            }
                            Text(isIPhone
                                 ? "iPhone OS 3 使用 iPhone 3G 的 S5L8900 芯片固定 128 MB 内存，由 S5LBox 引擎自动设置。"
                                 : "嘉宾只在运行时使用这个记忆. 下限值为iOS和其他应用程序留下更多的内存. 建议使用此iPhone:\(SystemMetrics.ramText(recommendedRAM)). 现在的可用内存空间:在512MBiOS的俯冲后,最多可达\(SystemMetrics.ramText(headroomCapMB));没有使用可用空间上方的值.")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundColor(.white.opacity(0.5))
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                Text("\(limits.minimumMB) MB")
                                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.35))
                                Spacer()
                                Text("\(limits.maximumMB) MB")
                                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.35))
                            }
                            if !isPlainFiles && !isIPhone {
                                Button(action: { ramMB = recommendedRAM }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "wand.and.stars")
                                            .font(.system(size: 10, weight: .bold))
                                        Text(clampedRAM == recommendedRAM
                                             ? "已设置为推荐值"
                                             : "使用推荐值：\(SystemMetrics.ramText(recommendedRAM))")
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    }
                                    .foregroundColor(accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(accent.opacity(0.12)))
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(clampedRAM == recommendedRAM)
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

                        VStack(alignment: .leading, spacing: 8) {
                            if isPlainFiles {
                                factRow("QEMU", "未启动（普通文件）")
                                factRow("客户机内存", "未使用")
                            } else if isIPhone {
                                factRow("引擎", "S5LBox S5L8900 · 固定 128 MB 内存")
                                factRow("已保存设置", "\(instance.ramMB) MB")
                            } else {
                                factRow("QEMU 实际获得", "\(previewResources.ramMB) MB 内存 · \(previewResources.cpuCount) 个核心")
                                factRow("已保存设置", "\(instance.ramMB) MB")
                                factRow("本机推荐值", "\(recommendedRAM) MB")
                                factRow("允许范围", "\(limits.minimumMB)–\(limits.maximumMB) MB")
                            }
                            factRow("本机 iPhone", "\(deviceProfile.modelName) · \(deviceProfile.cpuCores) 个核心 · \(SystemMetrics.memoryText(deviceProfile.deviceMemoryMB)) 内存")
                            factRow("架构", manifest?.resolvedArchitecture(for: instance.brand).displayName ?? instance.brand.architecture.displayName)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.white.opacity(0.035))
                        )

                        if isPlainFiles {
                            Label("这部手机仅保存普通文件，不会启动 QEMU；修改内存对它无效。", systemImage: "info.circle")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundColor(.orange.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let saveError = saveError {
                            Label(saveError, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundColor(.red.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(isIPhone
                             ? "iPhone OS 3 使用 iPhone 3G 固定的 128 MB 内存，这部手机没有可保存的内存设置。"
                             : "每个手机都有记忆 您所保存的值被存储在instance.json中, 在下一个启动时QEMU将它作为 -m 参数。RAM上方的iPhone可用空间可以让iOS停止应用,因此范围在可用空间封顶.")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.35))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("内存与资源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { save() }
                        .font(.system(size: 15, weight: .bold))
                        .disabled(isPlainFiles || isIPhone)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
    }

    private func save() {
        if store.setRAM(clampedRAM, for: instance) {
            presentationMode.wrappedValue.dismiss()
        } else {
            saveError = store.lastError ?? "内存设置保存失败。"
        }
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
