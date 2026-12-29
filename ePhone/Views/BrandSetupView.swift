//
//  BrandSetupView.swift
//  ePhone
//
//  Full-screen setup screen for every non-iPhone tile. It uses the same
//  structure as the iPhone 3G setup screen: model facts, device name, Guest
//  RAM, firmware actions and live setup progress. Setup adds the phone to the
//  Library.
//

import SwiftUI
import UIKit

struct BrandSetupView: View {
    @ObservedObject var store: LibraryStore
    let brand: PhoneBrand
    var onDone: (() -> Void)? = nil
    @Environment(\.presentationMode) private var presentationMode
    @StateObject private var provisioner = OneClickProvisioner()

    @State private var name = ""
    @State private var ramMB = 1024
    @State private var limits = GuestRAMLimits(minimumMB: 512, maximumMB: 512, preferredMB: 512)
    @State private var didPrepare = false
    @State private var activeSheet: BrandSetupSheet?
    @State private var savedInstanceID: UUID?
    @State private var coreInstalled = true
    @State private var isLinuxImport = false
    @State private var saveError: String?
    @State private var freeBytes: Int64 = 0

    private let accent = Color.blue

    init(store: LibraryStore, brand: PhoneBrand, onDone: (() -> Void)? = nil) {
        _store = ObservedObject(wrappedValue: store)
        self.brand = brand
        self.onDone = onDone
        // Start the RAM slider at the right range and value, so the first
        // frame never shows a placeholder range.
        let initialPreset = FirmwareCatalog.defaultItem(for: brand) ?? FirmwareCatalog.quantumOS
        let initialLimits = GuestResources.ramLimits(brand: brand, presetID: initialPreset.id)
        _limits = State(initialValue: initialLimits)
        _ramMB = State(initialValue: DeviceProfile.current().recommendedRAM(for: initialLimits))
    }

    /// Every brand has one catalogue preset, so the tile always has a setup
    /// entry. The iPhone tile uses IPhoneSetupView and never reaches this view.
    private var preset: FirmwareCatalogItem {
        FirmwareCatalog.defaultItem(for: brand) ?? FirmwareCatalog.quantumOS
    }

    /// Architecture the setup needs: the x86 core for the x86 presets, the
    /// brand default (ARM64) for every other preset.
    private var presetArchitecture: PhoneArchitecture {
        preset.guestArchitecture ?? brand.architecture
    }

    /// True when the Linux tile runs a local file instead of the Ubuntu Touch
    /// preset. That disk boots through the AArch64 UEFI firmware, so it uses
    /// the ARM64 core and its own RAM limits.
    private var isImportedLinux: Bool {
        brand == .linux && isLinuxImport
    }

    private var setupArchitecture: PhoneArchitecture {
        isImportedLinux ? .aarch64 : presetArchitecture
    }

    /// Presets that run on the x86 core: Ubuntu Touch, LuneOS and the
    /// BlackBerry 10 simulator.
    private var isX86VM: Bool {
        preset.id == FirmwareCatalog.ubuntuTouchID ||
        preset.id == FirmwareCatalog.palmLuneOSID ||
        preset.id == FirmwareCatalog.blackberry10ID
    }

    // MARK: - Body

    var body: some View {
        NavigationView {
            List {
                Section {
                    if isImportedLinux {
                        setupRow("型号", "Linux")
                        setupRow("System", "导入的 Linux 磁盘 ^ ARM64UEFI")
                        setupRow("引擎", "- ARM64号卫星")
                        setupRow("Firmware", "你导入的文件")
                        setupRow("存储空间", "8GB数据磁盘")
                    } else {
                        setupRow("型号", modelText)
                        setupRow("System", preset.version)
                        setupRow("引擎", "QEMU · \(presetArchitecture.displayName)")
                        setupRow("Firmware", "大约\(preset.sizeText)来自\(sourceText)")
                        setupRow("存储空间", "大约\(preset.setupFreeSpaceGB)GB设置免费")
                        fitRow
                    }
                } header: {
                    Text(isImportedLinux ? "Linux" : modelText)
                } footer: {
                    Text(isImportedLinux
                         ? "进口的Linux磁盘与ePhone中船舶的AArch64UEFI固件搭建. 文件保留在这个iPhone上."
                         : preset.resolvedAvailabilityNote)
                }

                Section("Name") {
                    TextField("\(brand.displayName) 1", text: $name)
                        .disabled(provisioner.isBusy)
                }

                Section {
                    ramRow
                    resourceFacts
                } header: {
                    Text("Resources")
                } footer: {
                    Text(resourcesFooter)
                }

                if !coreInstalled {
                    coreSection
                }

                Section {
                    Button(action: { startCreation(localFile: nil) }) {
                        Label("下载 \(systemTitle)", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(provisioner.isBusy || provisioner.phase == .completed)

                    Button(action: { activeSheet = .picker }) {
                        Label("导入文件...", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(provisioner.isBusy || provisioner.phase == .completed)
                } header: {
                    Text("Firmware")
                } footer: {
                    Text("您的手机在设置后留在图书馆。 在文件下载和解开时保持ePhone打开.")
                }

                if provisioner.isBusy {
                    progressSection
                }

                if let error = provisioner.errorMessage ?? saveError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    } header: {
                        Text("配置已停止")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(brand.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(provisioner.isBusy ? "Stop" : "取消") {
                        if provisioner.isBusy {
                            provisioner.cancel()
                        }
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .preferredColorScheme(.dark)
        .onAppear(perform: prepareInitialState)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            freeBytes = AppPaths.freeSpaceBytes()
        }
        .onChange(of: provisioner.phase) { phase in
            guard phase == .completed, let instance = provisioner.createdInstance else { return }
            guard savedInstanceID != instance.id else { return }
            savedInstanceID = instance.id
            guard store.markProvisioned(instance) else {
                // The phone files are on disk but instance.json could not be
                // written. Stay on the screen and show why.
                saveError = store.lastError ?? "手机无法保存。 腾出点空间再试一次"
                return
            }
            saveError = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let onDone = onDone {
                    onDone()
                } else {
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                DocumentPicker(onPick: { url in
                    activeSheet = nil
                    startCreation(localFile: url)
                }, onCancel: {
                    activeSheet = nil
                })
            case .core:
                CoreSetupSheet(brand: brand, architecture: setupArchitecture) {
                    coreInstalled = QEMUCoreSupport.report(for: brand, architecture: setupArchitecture).isFileFound
                }
            }
        }
        .onDisappear {
            if provisioner.isBusy {
                provisioner.cancel()
            }
        }
    }

    // MARK: - Info text

    private var titleParts: [String] {
        preset.title.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Model name from the preset title, e.g. "Galaxy" or "Alcatel One Touch
    /// Fire". A title without " / " drops its trailing bracket note.
    private var modelText: String {
        if titleParts.count > 1 { return titleParts[0] }
        let title = preset.title
        if let paren = title.firstIndex(of: "(") {
            let base = String(title[..<paren]).trimmingCharacters(in: .whitespaces)
            if !base.isEmpty { return base }
        }
        return title
    }

    /// Short system name for the download button, e.g. "One UI 8" or
    /// "QuantumOS 1.0".
    private var systemTitle: String {
        if let guest = preset.guestSystem, !guest.isEmpty { return guest }
        if titleParts.count > 1 {
            let raw = titleParts[1]
            if let paren = raw.firstIndex(of: "(") {
                let base = String(raw[..<paren]).trimmingCharacters(in: .whitespaces)
                if !base.isEmpty { return base }
            }
            return raw
        }
        return brand.platformLine
    }

    private var sourceText: String {
        if preset.availability == .freeHosted { return "ePhone的发布页面" }
        let link = preset.downloadURL.lowercased()
        if link.contains("archive.org") { return "互联网档案馆" }
        if link.contains("sourceforge.net") { return "SourceForge" }
        if link.contains("amazonaws.com") { return "亚马逊更新服务器" }
        if link.contains("github.com") { return "GitHub" }
        return "下载页面"
    }

    // MARK: - Resources

    private var maxGuestRAMMB: Int {
        max(256, GuestResources.headroomAvailableMB())
    }

    private var recommendedRAM: Int {
        DeviceProfile.current().recommendedRAM(for: limits)
    }

    private var ramRange: ClosedRange<Double> {
        let low = Double(min(limits.minimumMB, limits.maximumMB))
        let high = Double(max(limits.minimumMB, limits.maximumMB))
        return low...high
    }

    private var ramRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("客户机内存")
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Text(SystemMetrics.ramText(ramMB))
                    .foregroundColor(.secondary)
            }
            .font(.subheadline)
            if ramRange.upperBound > ramRange.lowerBound {
                Slider(value: Binding<Double>(get: { Double(ramMB) },
                                              set: { ramMB = Int($0) }),
                       in: ramRange,
                       step: 256)
                    .tint(accent)
                    .disabled(provisioner.isBusy || provisioner.phase == .completed)
            } else {
                Text("固定在\(SystemMetrics.ramText(ramMB)),而内存iOS则让ePhone停留在这个级别.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var resourceFacts: some View {
        if isImportedLinux {
            setupRow("CPU", "\(min(2, GuestResources.hostCPUCores))核心设备")
            setupRow("Disk", "你导入的磁盘")
            setupRow("Display", "由客户机设定")
        } else if preset.id == FirmwareCatalog.quantumOS.id {
            setupRow("CPU", "2个核心")
            setupRow("根磁盘", "512MB(固定)")
            setupRow("Display", "480 × 1040")
        } else if preset.id == FirmwareCatalog.openHarmonyID {
            setupRow("CPU", "\(min(4, GuestResources.hostCPUCores))核心设备")
            setupRow("Disks", "6 张固定原始镜像")
        } else if preset.id == FirmwareCatalog.windowsPhoneX86ID {
            setupRow("CPU", "2个核心(软件模拟)")
            setupRow("Disk", "从图像中固定 VHD")
            setupRow("Display", "由客户机设定")
        } else if preset.basePresetID != nil {
            setupRow("CPU", "\(min(GuestResources.gsiCPUCount, GuestResources.hostCPUCores))核心设备")
            setupRow("Disks", "LineageOS基地 +\(preset.guestSystem ?? "GSI")(vdc)")
        } else if preset.id == FirmwareCatalog.alcatelFirefoxOSID || preset.id == FirmwareCatalog.amazonFireOSID {
            let arm = preset.id == FirmwareCatalog.amazonFireOSID ? "ARM64" : "ARM32"
            setupRow("CPU", "\(min(2, GuestResources.hostCPUCores))核 *\(arm)内核")
            setupRow("Disks", "system.img + userdata.qcow2")
            setupRow("Display", "由客户机设定")
        } else if isX86VM {
            setupRow("CPU", "2个核心(软件模拟)")
            if preset.id == FirmwareCatalog.ubuntuTouchID {
                setupRow("Disk", "Ubuntu 触摸 x86-64 图像")
            } else if preset.id == FirmwareCatalog.palmLuneOSID {
                setupRow("Disk", "LuneOS x86-64 VMware 磁盘")
            } else {
                setupRow("Disk", "BlackBerry 10 模拟磁盘(显示为 8GB)")
            }
            setupRow("Display", "由客户机设定")
        } else {
            setupRow("CPU", "\(min(2, GuestResources.hostCPUCores))核心设备")
            setupRow("Disks", "包含在图像")
            setupRow("Display", "由客户机设定")
        }
    }

    private var resourceNote: String {
        if isImportedLinux {
            return "这个通过AArch64UEFI的固件导入了Linux磁盘靴,用于ePhone中的船舶,因此它使用ARM64核心. 第一个启动需要几分钟;StikDebugJIT加速."
        }
        if preset.id == FirmwareCatalog.alcatelFirefoxOSID {
            return "内核和ramdisk来自boot.img,188型MBsystem.img是主磁盘,userdata.qcow2持有应用数据. 客机RAM滑翔机覆盖512MB至4GB,仅限于可用内存空间iOS给ePhone. 第一个启动需要在解释器下额外时间;StikDebugJIT加速."
        }
        if preset.id == FirmwareCatalog.amazonFireOSID {
            return "设置解析更新,从boot.img中取出内核和ramdisk,并从传输列表和Brotli系统数据中重建system.img.userdata.qcow2持有应用数据. GuestRAM滑轮覆盖512MB至4GB,仅限于可用内存空间iOS给ePhone. 第一个启动在解释器下需要额外时间;StikDebugJIT加速."
        }
        if preset.id == FirmwareCatalog.quantumOS.id {
            return "图像携带自己的512MB磁盘,并使用2个核心.RAM可以设定从512MB到2GB,仅限于可用内存空间iOS给ePhone. 首个启动在解译器下需要额外时间;StikDebugJIT加速."
        }
        if preset.id == FirmwareCatalog.openHarmonyID {
            return "套件修补六盘,使用最多4个核心.RAM可以设定从1到4GB,从未超过ePhone的可用内存空间iOS报告. 第一个启动在解释器下需要额外时间;StikDebugJIT加速."
        }
        if preset.id == FirmwareCatalog.windowsPhoneX86ID {
            return "ZIP大约是2.2GB,并解包为2.9GB动态VHD,如Windows所写,它可以生长到10GB. 为它保留自由空间. 第一只启动在解译器下需要额外时间;StikDebugJIT加速."
        }
        if preset.basePresetID != nil {
            return "设置后,打开手机,并在LineageOS的启动菜单中,将 SELinux 设置为 Permissive 并从/dev/block/vdc.中选择 Boot GSIRAM滑块开始于为此iPhone推荐的数值,并可降低. 一个GSI最多使用8个核心,从未超过这个iPhone所拥有的."
        }
        if isX86VM {
            return "这个预设与PC机,SeaBIOS,一个IDE磁盘,USB输入和一个e1000网络卡一起运行在x86核心上. 第一个启动在解释器下需要额外时间;StikDebugJIT加速."
        }
        return "图像带有自己的磁盘,所以设置不会改变它们的大小. GuestRAM滑轮仍然适用,封顶为iPhone可用空间."
    }

    private var resourcesFooter: String {
        let headroom = "建议使用此iPhone:\(SystemMetrics.ramText(recommendedRAM)). GuestRAM仅限于可用内存空间iOS给ePhone(现在最多为\(SystemMetrics.ramText(maxGuestRAMMB))). 大一点的客人可以在手机启动时让iOS停止应用."
        return "\(headroom)\n\n\(resourceNote)"
    }

    // MARK: - Sections

    private var coreSection: some View {
        Section {
            Button(action: { activeSheet = .core }) {
                Label("修复模拟器核心", systemImage: "exclamationmark.triangle.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .disabled(provisioner.isBusy)
        } header: {
            Text("模拟器核心")
        } footer: {
            Text("模拟器核心还没有准备好。 设置仍然有效,已停止启动,直到核心准备好.")
        }
    }

    private var progressSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: provisioner.progress)
                    .tint(accent)
                HStack {
                    Text(provisioner.statusText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text("\(Int((provisioner.progress * 100).rounded()))%")
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                if !provisioner.detailText.isEmpty {
                    Text(provisioner.detailText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !provisioner.speedText.isEmpty {
                    Label(provisioner.speedText, systemImage: "speedometer")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Button(role: .destructive) {
                    provisioner.cancel()
                } label: {
                    Label("取消配置", systemImage: "xmark.circle")
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(provisioner.phase.title)
        } footer: {
            Text("在文件下载和解开时保持ePhone打开.")
        }
    }

    private func setupRow(_ title: String, _ value: String, valueColor: Color = .secondary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .foregroundColor(.primary)
            Spacer(minLength: 8)
            Text(value)
                .foregroundColor(valueColor)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private var fitRow: some View {
        // The fit is for the one-tap download. It hides while setup runs so
        // the row never shows the free space from before the download.
        if !provisioner.isBusy, provisioner.phase != .completed {
            let fit = InstallFit.check(brand: brand, freeBytes: freeBytes)
            if let text = fit.text {
                setupRow("下载适合", text, valueColor: fitColor(fit))
            }
        }
    }

    private func fitColor(_ fit: InstallFit) -> Color {
        switch fit {
        case .short: return .orange
        case .fits: return .green
        case .unknown: return .secondary
        }
    }

    // MARK: - Actions

    private func prepareInitialState() {
        guard !didPrepare else { return }
        didPrepare = true
        name = store.uniqueName(for: "\(brand.displayName) 1")
        limits = GuestResources.ramLimits(brand: brand, presetID: preset.id)
        ramMB = DeviceProfile.current().recommendedRAM(for: limits)
        coreInstalled = QEMUCoreSupport.report(for: brand, architecture: setupArchitecture).isFileFound
        freeBytes = AppPaths.freeSpaceBytes()
    }

    private func startCreation(localFile: URL?) {
        guard !provisioner.isBusy, provisioner.phase != .completed else { return }
        // A local file on the Linux tile is an imported Linux disk: it uses
        // the ARM64 core, ARM64 UEFI and the Linux RAM limits. A catalogue
        // download keeps the preset's x86 limits.
        let importedLinux = brand == .linux && localFile != nil
        isLinuxImport = importedLinux
        saveError = nil
        let effectiveLimits = importedLinux
            ? GuestResources.ramLimits(brand: .linux, presetID: nil)
            : GuestResources.ramLimits(brand: brand, presetID: preset.id)
        limits = effectiveLimits
        var effectiveRAM = ramMB
        if importedLinux || effectiveRAM < effectiveLimits.minimumMB || effectiveRAM > effectiveLimits.maximumMB {
            effectiveRAM = DeviceProfile.current().recommendedRAM(for: effectiveLimits)
            ramMB = effectiveRAM
        }
        let architecture: PhoneArchitecture = importedLinux ? .aarch64 : presetArchitecture
        coreInstalled = QEMUCoreSupport.report(for: brand, architecture: architecture).isFileFound
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = store.uniqueName(for: trimmed.isEmpty ? "\(brand.displayName) 1" : trimmed)
        let storageGB = brand.defaultStorageGB
        if let localFile = localFile {
            provisioner.importLocalFile(localFile,
                                        name: finalName,
                                        brand: brand,
                                        preset: preset,
                                        ramMB: effectiveRAM,
                                        storageGB: storageGB)
        } else {
            provisioner.createPhone(name: finalName,
                                    brand: brand,
                                    preset: preset,
                                    ramMB: effectiveRAM,
                                    storageGB: storageGB,
                                    overrideURL: nil)
        }
    }
}

private enum BrandSetupSheet: String, Identifiable {
    case picker
    case core

    var id: String { rawValue }
}
