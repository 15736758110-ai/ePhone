//
//  FirmwareInstaller.swift
//  ePhone
//
//  Step 4 of the provisioning pipeline: turns extracted firmware into the
//  virtual disks and boot files QEMU needs, then returns a manifest.
//

import Foundation
import Compression

enum InstallerError: LocalizedError {
    case noPayloadFound(String)
    case bootImageUnreadable(String)
    case manifestWriteFailed(String)
    case diskCreationFailed(String)

    var errorDescription: String? {
        switch self {
        case .noPayloadFound(let detail):
            return "未找到可用的固件内容。\(detail)"
        case .bootImageUnreadable(let detail):
            return "无法读取 Android 启动图像:\(detail)"
        case .manifestWriteFailed(let detail):
            return "设备清单没有写入:\(detail)"
        case .diskCreationFailed(let detail):
            return "未创建虚拟磁盘:\(detail)"
        }
    }
}

struct FirmwareInstaller {
    private static let gigabyte: Int64 = 1_073_741_824

    /// Builds all boot assets for the instance and returns its manifest.
    static func install(instance: VirtualPhoneInstance,
                        catalogItem: FirmwareCatalogItem?,
                        directory: URL,
                        extracted: [URL],
                        log: @escaping (String) -> Void,
                        progress: ((Double, String) -> Void)? = nil,
                        isCancelled: (() -> Bool)? = nil) throws -> DeviceManifest {
        try AppPaths.ensureDirectory(directory)

        var allFiles = extracted
        for file in ArchiveExtractor.files(in: directory) where !allFiles.contains(file) {
            allFiles.append(file)
        }

        switch instance.brand {
        case .iphone:
            return try installIPSW(instance: instance,
                                   catalogItem: catalogItem,
                                   directory: directory,
                                   files: allFiles,
                                   log: log)
        case .windowsPhone:
            return try installWindowsPhone(instance: instance,
                                           catalogItem: catalogItem,
                                           directory: directory,
                                           files: allFiles,
                                           log: log)
        case .linux:
            // The provisioner passes nil for an imported Linux disk and the
            // Ubuntu Touch preset for the catalogue files download.
            if catalogItem?.id == FirmwareCatalog.ubuntuTouchID {
                return try installUbuntuTouch(instance: instance,
                                              catalogItem: catalogItem,
                                              directory: directory,
                                              files: allFiles,
                                              log: log)
            }
            return try installLinux(instance: instance,
                                    catalogItem: catalogItem,
                                    directory: directory,
                                    files: allFiles,
                                    log: log)
        case .quantumOS:
            return try installQuantumOS(instance: instance,
                                        catalogItem: catalogItem,
                                        directory: directory,
                                        files: allFiles,
                                        log: log)
        case .huawei:
            if isOpenHarmony(catalogItem: catalogItem, files: allFiles) {
                return try installOpenHarmony(instance: instance,
                                              catalogItem: catalogItem,
                                              directory: directory,
                                              files: allFiles,
                                              log: log)
            }
            return try installAndroid(instance: instance,
                                      catalogItem: catalogItem,
                                      directory: directory,
                                      files: allFiles,
                                      log: log)
        case .palm:
            // A LuneOS package (catalogue ZIP or a user file) holds a VMDK.
            // Anything else on the Palm tile stays firmware files.
            let hasLuneOSDisk = allFiles.contains { $0.pathExtension.lowercased() == "vmdk" && !$0.hasDirectoryPath }
            if catalogItem?.id == FirmwareCatalog.palmLuneOSID && hasLuneOSDisk {
                return try installLuneOS(instance: instance,
                                         catalogItem: catalogItem,
                                         directory: directory,
                                         files: allFiles,
                                         log: log)
            }
            return try installPlainFiles(instance: instance,
                                         catalogItem: catalogItem,
                                         directory: directory,
                                         log: log)
        case .blackberry:
            // A BlackBerry 10 simulator comes as the vendor .bin installer
            // (with the simulator ZIP inside it), or as that simulator ZIP or
            // its .vmdk disk on its own. Other files on the BlackBerry tile
            // stay firmware files.
            let hasBlackBerryDisk = allFiles.contains {
                let ext = $0.pathExtension.lowercased()
                return (ext == "bin" || ext == "vmdk") && !$0.hasDirectoryPath
            }
            if catalogItem?.id == FirmwareCatalog.blackberry10ID && hasBlackBerryDisk {
                return try installBlackBerry(instance: instance,
                                             catalogItem: catalogItem,
                                             directory: directory,
                                             files: allFiles,
                                             log: log)
            }
            return try installPlainFiles(instance: instance,
                                         catalogItem: catalogItem,
                                         directory: directory,
                                         log: log)
        case .alcatel:
            return try installAlcatel(instance: instance,
                                      catalogItem: catalogItem,
                                      directory: directory,
                                      files: allFiles,
                                      log: log,
                                      progress: progress)
        case .amazon:
            return try installAmazon(instance: instance,
                                     catalogItem: catalogItem,
                                     directory: directory,
                                     files: allFiles,
                                     log: log,
                                     progress: progress,
                                     isCancelled: isCancelled)
        case .android, .xiaomi, .samsung, .oneplus, .oppo, .tecno, .infinix:
            return try installAndroid(instance: instance,
                                      catalogItem: catalogItem,
                                      directory: directory,
                                      files: allFiles,
                                      log: log)
        }
    }

    // MARK: - OpenHarmony

    /// True for the OpenHarmony QEMU package. The catalogue id marks the
    /// preset; the file-name check also lets a local tar.gz import use the
    /// same path.
    private static func isOpenHarmony(catalogItem: FirmwareCatalogItem?, files: [URL]) -> Bool {
        if catalogItem?.id == FirmwareCatalog.openHarmonyID {
            return true
        }
        let names = Set(files.map { $0.lastPathComponent.lowercased() })
        return names.contains("sys_prod.img") && names.contains("updater.img") && names.contains("ramdisk.img")
    }

    /// Installs the OpenHarmony 7.0 arm64 QEMU phone package from
    /// harmony-contrib/ohos-qemu. The layout matches the upstream
    /// vendor/ohemu qemu_profile.json: Image + ramdisk.img are loaded with
    /// -kernel and -initrd, and six raw disks attach in the order updater,
    /// system, vendor, sys_prod, chip_prod, userdata. Linux names the virtio
    /// block devices in reverse attach order, which gives the /dev/block/vda
    /// to vde mapping in the kernel command line below.
    private static func installOpenHarmony(instance: VirtualPhoneInstance,
                                           catalogItem: FirmwareCatalogItem?,
                                           directory: URL,
                                           files: [URL],
                                           log: (String) -> Void) throws -> DeviceManifest {
        let required = ["Image", "ramdisk.img", "updater.img", "system.img",
                        "vendor.img", "sys_prod.img", "chip_prod.img", "userdata.img"]
        var located: [String: URL] = [:]
        for name in required {
            guard let file = files.first(where: { $0.lastPathComponent.lowercased() == name.lowercased() }) else {
                throw InstallerError.noPayloadFound("OpenHarmony包丢失\(name). 使用全上游臂64手机tar.gz.")
            }
            located[name] = file
        }

        func adopt(_ source: URL, as name: String) throws {
            let destination = directory.appendingPathComponent(name)
            if source.standardizedFileURL == destination.standardizedFileURL {
                return
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            do {
                // Move, not copy: the six images are several gigabytes.
                try FileManager.default.moveItem(at: source, to: destination)
            } catch {
                try FileManager.default.copyItem(at: source, to: destination)
                try? FileManager.default.removeItem(at: source)
            }
        }

        for name in required {
            guard let source = located[name] else { continue }
            try adopt(source, as: name)
            log("打开磁盘:\(name)")
        }

        let bootArguments = "default_boot_device=a003e00.virtio_mmio sn=ephone0001 ip=dhcp loglevel=4 console=ttyAMA0,115200 init=/bin/init ohos.boot.hardware=virt root=/dev/ram0 rw ohos.required_mount.system=/dev/block/vde@/usr@ext4@ro,barrier=1@wait,required ohos.required_mount.vendor=/dev/block/vdd@/vendor@ext4@ro,barrier=1@wait,required ohos.required_mount.sys_prod=/dev/block/vdc@/sys_prod@ext4@rw,barrier=1@wait,required ohos.required_mount.chip_prod=/dev/block/vdb@/chip_prod@ext4@rw,barrier=1@wait,required ohos.required_mount.data=/dev/block/vda@/data@ext4@nosuid,nodev,noatime,barrier=1,data=ordered,noauto_da_alloc@wait,reservedsize=104857600"

        let extraDisks = [
            ManifestDisk(file: "system.img", serial: "system"),
            ManifestDisk(file: "vendor.img", serial: "vendor"),
            ManifestDisk(file: "sys_prod.img", serial: "sys_prod"),
            ManifestDisk(file: "chip_prod.img", serial: "chip_prod"),
            ManifestDisk(file: "userdata.img", serial: "userdata", readOnly: false)
        ]

        var notes = [
            "OpenHarmony 7.0 arm64 来自和谐的连接/ohos-qemu.ePhone检查其SHA-256的手机系统镜像,并使用自己的内核,ramdisk和六盘.",
            "具有上游TCG配方的VM启动:virt机器,cortex-a57,最多4个核心(比iPhone拥有的更远),用户-mode网络,virtio-gpu和PCI平板电脑和键盘.",
            "ePhone在六盘上设置了OpenHarmony. 第一个启动在解释器下需要额外时间;StikDebugJIT加速.",
            "用户数据图像是数据磁盘. 存储滑块不会调整大小。"
        ]
        if instance.brand != .huawei {
            notes.insert("这个预设目标为Mate身体. 嘉宾系统是OpenHarmony,而不是HarmonyOS.", at: 0)
        }
        if catalogItem == nil {
            notes.insert("从软件包文件中检测到本地的 OpenHarmony 导入。", at: 0)
        }
        log("OpenHarmony:图像,ramdisk.img和6个原始磁盘已经准备好.")

        return DeviceManifest(primaryDisk: "updater.img",
                              userDataDisk: nil,
                              snapshotDisk: "userdata.img",
                              kernel: "Image",
                              ramdisk: "ramdisk.img",
                              bios: nil,
                              extraDisks: extraDisks,
                              guestProfile: "openharmony",
                              bootArguments: bootArguments,
                              machine: "virt",
                              cpu: "cortex-a57",
                              extraQEMUArgs: [],
                              displayWidth: 720,
                              displayHeight: 1280,
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - Android / HyperOS / One UI / OpenHarmony

    private static func installAndroid(instance: VirtualPhoneInstance,
                                       catalogItem: FirmwareCatalogItem?,
                                       directory: URL,
                                       files: [URL],
                                                                               log: (String) -> Void) throws -> DeviceManifest {
        // A ready QEMU Android VM (the LineageOS builds) ships two qcow2 disks
        // and a UEFI variable store instead of a system image and boot.img.
        let hasVMData = files.contains { $0.lastPathComponent.lowercased() == "vdb.qcow2" }
        let hasVMVars = files.contains { $0.lastPathComponent.lowercased() == "efi_vars.fd" }
        if let vda = files.first(where: { $0.lastPathComponent.lowercased() == "vda.qcow2" }),
           hasVMData, hasVMVars {
            return try installAndroidVM(instance: instance,
                                       catalogItem: catalogItem,
                                       directory: directory,
                                       files: files,
                                       vda: vda,
                                       log: log)
        }

        let payloadExtensions = ["img", "bin", "raw", "iso"]
        guard let payload = largest(files,
                                    extensions: payloadExtensions,
                                    excludingNames: ["boot.img", "kernel", "ramdisk.img"]) else {
            throw InstallerError.noPayloadFound("归档不包含.img或.bin系统镜像.")
        }
        log("系统有效载荷:\(payload.lastPathComponent)")

        let systemDestination = directory.appendingPathComponent("system.img")
        if payload.standardizedFileURL != systemDestination.standardizedFileURL {
            if FileManager.default.fileExists(atPath: systemDestination.path) {
                try FileManager.default.removeItem(at: systemDestination)
            }
            // Move when the payload is already on the same volume (the usual
            // case), so a multi-GB system image is not copied twice. Fall back
            // to copy for a payload on another volume.
            do {
                try FileManager.default.moveItem(at: payload, to: systemDestination)
                log("将系统镜像移动到system.img")
            } catch {
                try FileManager.default.copyItem(at: payload, to: systemDestination)
                try? FileManager.default.removeItem(at: payload)
                log("将系统镜像复制到system.img")
            }
        }

        if AndroidSparseImage.isSparse(systemDestination) {
            log("系统镜像稀少. 正在转换为原始...")
            let rawTemporary = directory.appendingPathComponent("system-raw.img")
            try AndroidSparseImage.convert(systemDestination, to: rawTemporary)
            try FileManager.default.removeItem(at: systemDestination)
            try FileManager.default.moveItem(at: rawTemporary, to: systemDestination)
            log("Sparse 图像转换为原始。")
        }

        var kernelName: String?
        var ramdiskName: String?
        var bootArguments: String?

        if let bootImageURL = files.first(where: {
            $0.lastPathComponent.lowercased().contains("boot") && $0.pathExtension.lowercased() == "img"
        }), let bootImage = try? AndroidBootImage.parse(contentsOf: bootImageURL) {
            let kernelURL = directory.appendingPathComponent("kernel")
            let ramdiskURL = directory.appendingPathComponent("ramdisk.img")
            try bootImage.kernel.write(to: kernelURL, options: .atomic)
            if !bootImage.ramdisk.isEmpty {
                try bootImage.ramdisk.write(to: ramdiskURL, options: .atomic)
                ramdiskName = "ramdisk.img"
            }
            kernelName = "kernel"
            bootArguments = bootImage.commandLine
            log("从\(bootImageURL.lastPathComponent)中提取出内核和ramdisk.")
        } else {
            if let kernel = files.first(where: {
                let name = $0.lastPathComponent.lowercased()
                return name == "kernel" || name.hasPrefix("kernel") || name == "image.gz" || name == "image"
            }) {
                let destination = directory.appendingPathComponent("kernel")
                if kernel.standardizedFileURL != destination.standardizedFileURL {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: kernel, to: destination)
                }
                kernelName = "kernel"
                log("使用存档的内核文件。")
            }
            if let ramdisk = files.first(where: {
                let name = $0.lastPathComponent.lowercased()
                return name == "ramdisk.img" || name.hasPrefix("ramdisk") || name == "initrd.img"
            }) {
                let destination = directory.appendingPathComponent("ramdisk.img")
                if ramdisk.standardizedFileURL != destination.standardizedFileURL {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: ramdisk, to: destination)
                }
                ramdiskName = "ramdisk.img"
                log("使用存档的ramdisk。")
            }
        }

        let userDataURL = directory.appendingPathComponent("userdata.qcow2")
        let userDataSize = Int64(max(instance.storageGB, 2)) * gigabyte
        try DiskImageFactory.createQCOW2Disk(at: userDataURL, virtualSizeBytes: userDataSize)
        log("创建了userdata.qcow2(\(instance.storageGB)GB虚拟).")

        var notes: [String] = []
        if kernelName == nil {
            notes.append("在这个档案中找不到boot.img,内核或ramdisk. 使用带有启动图像的预设,或者添加Treble启动图像.")
        }
        if bootArguments == nil {
            bootArguments = "console=ttyAMA0 androidboot.hardware=ranchu androidboot.selinux=permissive"
        }

        let manifest = DeviceManifest(primaryDisk: "system.img",
                                      userDataDisk: "userdata.qcow2",
                                      snapshotDisk: "userdata.qcow2",
                                      kernel: kernelName,
                                      ramdisk: ramdiskName,
                                      bios: nil,
                                      bootArguments: bootArguments,
                                      machine: instance.brand.qemuMachine,
                                      cpu: instance.brand.architecture.defaultCPU,
                                      extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                                      displayWidth: Int(instance.brand.defaultDisplaySize.width),
                                      displayHeight: Int(instance.brand.defaultDisplaySize.height),
                                      notes: notes,
                                      installedAt: Date())
        return manifest
    }

    /// Installs a QEMU-ready Android VM: two VirtIO disks, a writable UEFI
    /// variable store and the bundled UEFI code. The image carries its own
    /// kernel, so there is no boot.img and no kernel argument line.
    private static func installAndroidVM(instance: VirtualPhoneInstance,
                                         catalogItem: FirmwareCatalogItem?,
                                         directory: URL,
                                         files: [URL],
                                         vda: URL,
                                         log: (String) -> Void) throws -> DeviceManifest {
        guard let vdb = files.first(where: { $0.lastPathComponent.lowercased() == "vdb.qcow2" }) else {
            throw InstallerError.noPayloadFound("Android VM拥有vda.qcow2,但没有vdb.qcow2数据磁盘.")
        }
        guard let varsSource = files.first(where: { $0.lastPathComponent.lowercased() == "efi_vars.fd" }) else {
            throw InstallerError.noPayloadFound("Android VM没有efi_vars.fdUEFI可变商店.")
        }

        func adopt(_ source: URL, as name: String) throws -> String {
            let destination = directory.appendingPathComponent(name)
            if source.standardizedFileURL != destination.standardizedFileURL {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                // Move, not copy: the disks are gigabytes.
                try FileManager.default.moveItem(at: source, to: destination)
            }
            guard FileManager.default.fileExists(atPath: destination.path) else {
                throw InstallerError.noPayloadFound("Android\(name)文件在提取后丢失.")
            }
            return name
        }

        let primaryDisk = try adopt(vda, as: "vda.qcow2")
        let userDataDisk = try adopt(vdb, as: "vdb.qcow2")
        let firmwareVars = try adopt(varsSource, as: "efi_vars.fd")

        guard let firmware = Bundle.main.url(forResource: "edk2-aarch64-code", withExtension: "fd") else {
            throw InstallerError.noPayloadFound("UEFI固件不见了 使用QEMU核心安装应用程序.")
        }
        let firmwareDestination = directory.appendingPathComponent("edk2-aarch64-code.fd")
        if !FileManager.default.fileExists(atPath: firmwareDestination.path) {
            try FileManager.default.copyItem(at: firmware, to: firmwareDestination)
        }

        var notes = [
            "QEMU的LineageOS 24从捆绑的UEFI固件开始. 不包括谷歌应用程序.",
            "VM从自己的磁盘和捆绑的UEFI固件开始. 第一只启动在解释器下需要额外时间;StikDebugJIT加速.",
            "图像本身的数据磁盘被使用;存储设置不会调整其大小."
        ]
        log("Android 虚拟机:\(primaryDisk),\(userDataDisk),\(firmwareVars).")
        log("附上捆绑的UEFI固件.")

        return DeviceManifest(primaryDisk: primaryDisk,
                              userDataDisk: userDataDisk,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: "edk2-aarch64-code.fd",
                              firmwareVars: firmwareVars,
                              bootArguments: nil,
                              machine: "virt",
                              cpu: "max,pauth-impdef=on",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: Int(instance.brand.defaultDisplaySize.width),
                              displayHeight: Int(instance.brand.defaultDisplaySize.height),
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - QuantumOS

    /// Installs the Xubit / QuantumOS image: its own custom arm64 kernel,
    /// its initramfs and a 512 MB root disk. QEMU starts the kernel directly:
    /// no UEFI or other third-party boot firmware is used. The shell, apps and
    /// local store come from the root disk. There is no data disk: /home lives
    /// on the root disk.
    private static func installQuantumOS(instance: VirtualPhoneInstance,
                                         catalogItem: FirmwareCatalogItem?,
                                         directory: URL,
                                         files: [URL],
                                         log: (String) -> Void) throws -> DeviceManifest {
        guard let kernelSource = files.first(where: {
            let name = $0.lastPathComponent.lowercased()
            return name == "image" || name.hasPrefix("vmlinuz")
        }) else {
            throw InstallerError.noPayloadFound("量子OS包缺少图像(内核). 使用量子OS 1.0 ZIP.")
        }
        guard let initrdSource = files.first(where: {
            let name = $0.lastPathComponent.lowercased()
            return name.hasPrefix("initrd") || name.hasPrefix("initramfs")
        }) else {
            throw InstallerError.noPayloadFound("量子OS包丢失initrd.img.")
        }
        guard let payload = files.first(where: { $0.lastPathComponent.lowercased() == "system.img" })
            ?? largest(files, extensions: ["img", "raw", "qcow2"], excludingNames: ["initrd.img", "initramfs.img"]) else {
            throw InstallerError.noPayloadFound("量子OS包丢失system.img.")
        }

        func adopt(_ source: URL, to name: String, move: Bool) throws {
            let destination = directory.appendingPathComponent(name)
            if source.standardizedFileURL == destination.standardizedFileURL {
                return
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            if move {
                try FileManager.default.moveItem(at: source, to: destination)
            } else {
                try FileManager.default.copyItem(at: source, to: destination)
            }
        }

        try adopt(kernelSource, to: "kernel", move: false)
        try adopt(initrdSource, to: "initrd.img", move: false)
        try adopt(payload, to: "system.img", move: true)
        log("量子OS:内核,initrd.img和system.img都准备好了.")

        let notes = [
            "舒比特是这个品牌. QuantumOS 1.0是它的免费手机系统(GPL-3.0-or-later),有自己的自定义内核,外壳,内置的apps和当地商店.",
            "量子OS直接给自己的内核穿靴. 没有使用UEFI或其他第三方启动固件。 ePhone显示Xubit的启动屏幕,直到 shell绘制 Home.",
            "512MB磁盘是固定的,并持有/home,所以注释,主题和安装的加载持续. 图像使用2个核心.RAM由客户机内存滑轮设定在512MB和2GB之间,仅限于可用内存空间iOS给应用.",
            "内核文件(内核)和initramfs(initrd.img)是设备文件夹中的普通文件. 在ePhone寄存器中替换它们或重建来自QuantumOS/的图像. 没有锁定的装货机。",
            "量子OS以内置的应用程序打开其Home屏幕,并可以触摸输入. 第一个启动在解释器下需要额外时间;StikDebugJIT加速."
        ]
        log("量子OS:附着自己的内核,initramfs和根磁盘. 没有使用UEFI固件.")

        return DeviceManifest(primaryDisk: "system.img",
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: "kernel",
                              ramdisk: "initrd.img",
                              bios: nil,
                              guestProfile: "quantumos",
                              bootArguments: "root=/dev/vda rw console=ttyAMA0 loglevel=3",
                              machine: "virt",
                              cpu: "cortex-a57",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 480,
                              displayHeight: 1040,
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - Ubuntu Touch (x86-64 QEMU image)

    /// Installs the Ubuntu Touch x86-64 QEMU image that ePhone hosts for the
    /// Linux tile. The image is a complete PC disk: its own kernel, initrd,
    /// bootloader and root filesystem. The x86 core boots it from an IDE disk
    /// with the bundled SeaBIOS and VGA ROM. No UEFI image is needed.
    private static func installUbuntuTouch(instance: VirtualPhoneInstance,
                                           catalogItem: FirmwareCatalogItem?,
                                           directory: URL,
                                           files: [URL],
                                           log: (String) -> Void) throws -> DeviceManifest {
        guard let payload = largest(files,
                                    extensions: ["qcow2", "img", "raw"],
                                    excludingNames: []) else {
            throw InstallerError.noPayloadFound("Ubuntu Touch下载不包含磁盘镜像(.qcow2或.img).")
        }
        let diskName = payload.pathExtension.lowercased() == "qcow2" ? "ubuntu-touch.qcow2" : "ubuntu-touch.img"
        let disk = directory.appendingPathComponent(diskName)
        if payload.standardizedFileURL != disk.standardizedFileURL {
            if FileManager.default.fileExists(atPath: disk.path) {
                try FileManager.default.removeItem(at: disk)
            }
            // Move, not copy: the image is several gigabytes.
            do {
                try FileManager.default.moveItem(at: payload, to: disk)
            } catch {
                try FileManager.default.copyItem(at: payload, to: disk)
                try? FileManager.default.removeItem(at: payload)
            }
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: disk.path)
        log("Ubuntu Touch x86-64:\(diskName)已准备好用于x86核.")
        let notes = [
            "Ubuntu Touch (UBports) x86-64QEMU图像. 图像是免费软件,ePhone主机是这个压缩的拷贝,所以Linux卡片设置在一次点击中,有一个下载(约1.2GB),流到手机上的5GB磁盘.",
            "该图像是一个完整的PC磁盘,拥有自己的内核,initrd,bootloader和root文件系统. ePhone用PC机,SeaBIOS,一台IDE磁盘,USB平板电脑和键盘输入以及一台e1000网络卡在x86核心上运行. 不需要其他启动文件。",
            "RAM来自手机的GuestRAM设置(1-2GB),受可用内存空间iOS给ePhone的限制. 第一只启动在解译器下需要额外时间;StikDebugJIT加速.",
            "Ubuntu Touch使用自己的显示器和OpenStore用于应用. 通过 ePhone 显示器和 USB 平板电脑和键盘进行磁带和打字."
        ]
        return DeviceManifest(primaryDisk: diskName,
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              guestProfile: "x86-vm",
                              bootArguments: nil,
                              machine: "pc",
                              cpu: "max",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 720,
                              displayHeight: 1280,
                              videoDevice: "std",
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - LuneOS (x86-64 emulator)

    /// Installs the official LuneOS qemux86-64 emulator disk from webOS-ports.
    /// The ZIP holds one VMDK disk and its OVF descriptor. The x86 core boots
    /// the VMDK as an IDE disk with the bundled SeaBIOS and VGA ROM.
    private static func installLuneOS(instance: VirtualPhoneInstance,
                                      catalogItem: FirmwareCatalogItem?,
                                      directory: URL,
                                      files: [URL],
                                      log: (String) -> Void) throws -> DeviceManifest {
        let images = files.filter { $0.pathExtension.lowercased() == "vmdk" && !$0.hasDirectoryPath }
        let primaryImages = images.filter { !$0.lastPathComponent.lowercased().contains("-s0") }
        let payload = primaryImages.first(where: { ArchiveExtractor.fileSize($0) < 1_048_576 })
            ?? primaryImages.first
        guard let payload = payload else {
            if images.isEmpty {
                throw InstallerError.noPayloadFound("LuneOS模拟器ZIP不包含.vmdk磁盘.")
            }
            throw InstallerError.noPayloadFound("LuneOS模拟器ZIP只拆分了.vmdk范围,没有磁盘描述符.")
        }
        let diskName = "luneos.vmdk"
        let disk = directory.appendingPathComponent(diskName)
        if payload.standardizedFileURL != disk.standardizedFileURL {
            if FileManager.default.fileExists(atPath: disk.path) {
                try FileManager.default.removeItem(at: disk)
            }
            // Move, not copy: the virtual disk is about 1.6 GB.
            do {
                try FileManager.default.moveItem(at: payload, to: disk)
            } catch {
                try FileManager.default.copyItem(at: payload, to: disk)
                try? FileManager.default.removeItem(at: payload)
            }
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: disk.path)
        // The OVF descriptor is no longer needed by QEMU.
        for file in files where file.pathExtension.lowercased() == "ovf" {
            try? FileManager.default.removeItem(at: file)
        }
        log("LuneOS x86-64:\(diskName)为x86核心准备.")
        let notes = [
            "LuneOS(社区webOS构建自WebOS-ports)x86-64模拟磁盘,来自该项目自己的GitHub发行. ePhone检查了SHA-256并解开.vmdk磁盘;没有锁,图像是自由软件.",
            "ePhone将VMDK设置为x86核心的IDE磁盘,使用PC机,SeaBIOS,USB平板电脑和键盘输入,e1000网络卡和virtio-gpu显示.",
            "RAM来自手机的GuestRAM设置(1-2GB),受可用内存空间iOS给ePhone的限制. 第一只启动在解译器下需要额外时间;StikDebugJIT加速."
        ]
        return DeviceManifest(primaryDisk: diskName,
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              guestProfile: "x86-vm",
                              bootArguments: nil,
                              machine: "pc",
                              cpu: "max",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 720,
                              displayHeight: 1280,
                              videoDevice: "virtio",
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - BlackBerry 10 simulator (x86 VMware disk)

    /// Installs the BlackBerry 10 Device Simulator. The catalogue download is
    /// BlackBerry's Linux installer (a shell script with a ZIP appended). The
    /// installer ZIP holds the simulator ZIP, which holds the VMware VMDK
    /// disk. ePhone pulls the simulator ZIP out of the installer, unpacks the
    /// VMDK and deletes the 1.1 GB installer so only the disk stays on the
    /// phone. A simulator ZIP or .vmdk that the user supplies on the tile
    /// skips the installer step.
    private static func installBlackBerry(instance: VirtualPhoneInstance,
                                          catalogItem: FirmwareCatalogItem?,
                                          directory: URL,
                                          files: [URL],
                                          log: (String) -> Void) throws -> DeviceManifest {
        let folder = directory.appendingPathComponent("blackberry")
        try AppPaths.ensureDirectory(folder)
        let candidates = files + ArchiveExtractor.files(in: folder)
        if let installer = candidates.first(where: { $0.pathExtension.lowercased() == "bin" && !$0.hasDirectoryPath }) {
            let innerZip = folder.appendingPathComponent("simulator.zip")
            log("BlackBerry 10:将模拟器ZIP从安装器中拉出...")
            _ = try ArchiveExtractor.extractEntry(archive: installer,
                                                  matchingSuffix: "BlackBerry10Simulator-BB10_3_1.zip",
                                                  to: innerZip,
                                                  progress: { _ in })
            log("BlackBerry 10:解开模拟磁盘...")
            _ = try ArchiveExtractor.extract(archive: innerZip, to: folder, progress: { _ in })
            try? FileManager.default.removeItem(at: innerZip)
            try? FileManager.default.removeItem(at: installer)
        }

        let vmds = ArchiveExtractor.files(in: folder).filter { $0.pathExtension.lowercased() == "vmdk" }
        // Prefer the small text descriptor. A lone non "-s0" VMDK can be a
        // monolithic sparse disk, but split "-s0" extent files alone cannot
        // be opened by QEMU without their descriptor.
        let primaryCandidates = vmds.filter { !$0.lastPathComponent.lowercased().contains("-s0") }
        let descriptor = primaryCandidates.first(where: { ArchiveExtractor.fileSize($0) < 1_048_576 })
            ?? primaryCandidates.first
        guard let descriptor = descriptor else {
            if vmds.isEmpty {
                throw InstallerError.noPayloadFound("BlackBerry 10模拟器包不包含.vmdk磁盘.")
            }
            throw InstallerError.noPayloadFound("BlackBerry 10 套件只拆分 .vmdk 范围,没有磁盘描述符. 以 .vmdk 描述符导入完整的模拟器 ZIP。")
        }
        // Make sure the disk files are writable for QEMU.
        for disk in vmds {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: disk.path)
        }
        let relative = relativePath(of: descriptor, in: directory)
        log("BlackBerry 10:\(descriptor.lastPathComponent)为x86核心准备.")
        let notes = [
            "BlackBerry自己的BlackBerry 10设备模拟器为Linux(BB10 10.3.1 build 2576, 2015),真实的BlackBerry 10 OS图像发布用于应用测试,来自社区 互联网档案馆 ePhone检查MD5. BlackBerry 10停用,适用卖主条款.",
            "ePhone从手机安装器中提取模拟器ZIP并删除安装器和中间的ZIP,因此只有VMware磁盘留在黑莓/.下. 在卡片上导入的模拟器ZIP或其.vmdk磁盘的设置方式相同. ePhone将VMDK设置为x86核心的IDE磁盘,配有PC机,SeaBIOS,USB平板电脑和键盘输入以及e1000网络卡.",
            "模拟器磁盘是稀有的:它从大约1.9GB开始,随着BlackBerry 10的写作,可以成长到它的8GB虚拟尺寸. 为它保留iPhone上的自由空间.",
            "RAM来自手机的GuestRAM设置(1-2GB),受可用内存空间iOS给ePhone的限制. 第一只启动在解译器下需要额外时间;StikDebugJIT加速."
        ]
        return DeviceManifest(primaryDisk: relative,
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              guestProfile: "x86-vm",
                              bootArguments: nil,
                              machine: "pc",
                              cpu: "max",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 720,
                              displayHeight: 1280,
                              videoDevice: "std",
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - Direct boot (Firefox OS, Fire OS)

    /// Finds and parses the main boot.img. An exact "boot.img" name wins, so
    /// vendor_boot.img or recovery images are never mistaken for it.
    private static func parseBootImage(files: [URL]) -> (url: URL, image: AndroidBootImage)? {
        let images = files.filter { $0.pathExtension.lowercased() == "img" && !$0.hasDirectoryPath }
        func priority(_ url: URL) -> Int {
            let name = url.lastPathComponent.lowercased()
            if name == "boot.img" { return 0 }
            if name.contains("boot") && !name.contains("vendor") && !name.contains("recovery") { return 1 }
            return 2
        }
        let ordered = images.enumerated().sorted { first, second in
            let a = priority(first.element), b = priority(second.element)
            if a != b { return a < b }
            return first.offset < second.offset
        }.map { $0.element }
        for candidate in ordered {
            if let image = try? AndroidBootImage.parse(contentsOf: candidate), !image.kernel.isEmpty {
                return (candidate, image)
            }
        }
        return nil
    }

    /// Moves `source` to `destination` when possible (both live on the phone
    /// volume), so a multi-GB image is not copied twice.
    private static func adoptDisk(_ source: URL,
                                  to destination: URL,
                                  log: (String) -> Void) throws {
        if source.standardizedFileURL == destination.standardizedFileURL { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        do {
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            try FileManager.default.copyItem(at: source, to: destination)
            try? FileManager.default.removeItem(at: source)
        }
        log("将\(source.lastPathComponent)移至\(destination.lastPathComponent).")
    }

    /// Builds the manifest for a guest that boots the kernel and ramdisk from a
    /// boot.img with a raw system.img as the primary disk and a qcow2 data disk.
    private static func directBootManifest(instance: VirtualPhoneInstance,
                                           bootImage: AndroidBootImage,
                                           bootImageName: String,
                                           systemDiskName: String,
                                           directory: URL,
                                           catalogItem: FirmwareCatalogItem?,
                                           cpu: String,
                                           displayWidth: Int,
                                           displayHeight: Int,
                                           notes: [String],
                                           log: (String) -> Void) throws -> DeviceManifest {
        let kernelURL = directory.appendingPathComponent("kernel")
        let ramdiskURL = directory.appendingPathComponent("ramdisk.img")
        try bootImage.kernel.write(to: kernelURL, options: .atomic)
        var ramdiskName: String?
        if !bootImage.ramdisk.isEmpty {
            try bootImage.ramdisk.write(to: ramdiskURL, options: .atomic)
            ramdiskName = "ramdisk.img"
        }
        log("从\(bootImageName)中提取出内核和ramdisk.")
        let userDataURL = directory.appendingPathComponent("userdata.qcow2")
        let userDataSize = Int64(max(instance.storageGB, 2)) * gigabyte
        try DiskImageFactory.createQCOW2Disk(at: userDataURL, virtualSizeBytes: userDataSize)
        log("创建了userdata.qcow2(\(instance.storageGB)GB虚拟).")
        var bootArguments = bootImage.commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if bootArguments.isEmpty {
            bootArguments = "console=ttyAMA0 androidboot.hardware=ranchu androidboot.selinux=permissive"
        }
        return DeviceManifest(primaryDisk: systemDiskName,
                              userDataDisk: "userdata.qcow2",
                              snapshotDisk: "userdata.qcow2",
                              kernel: "kernel",
                              ramdisk: ramdiskName,
                              bios: nil,
                              bootArguments: bootArguments,
                              machine: instance.brand.qemuMachine,
                              cpu: cpu,
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: displayWidth,
                              displayHeight: displayHeight,
                              notes: notes,
                              installedAt: Date())
    }

    /// Installs the Alcatel One Touch Fire (hamachi) Firefox OS 1.3 stock
    /// firmware: kernel and ramdisk from boot.img, the 188 MB system.img as
    /// the primary disk and a qcow2 data disk. The 32-bit ARM kernel runs on
    /// the ARM engine with the cortex-a15 CPU.
    private static func installAlcatel(instance: VirtualPhoneInstance,
                                       catalogItem: FirmwareCatalogItem?,
                                       directory: URL,
                                       files: [URL],
                                       log: (String) -> Void,
                                       progress: ((Double, String) -> Void)?) throws -> DeviceManifest {
        let folder = directory.appendingPathComponent(FirmwareCatalog.alcatelFirefoxOS.plainFolder)
        let candidates = files + ArchiveExtractor.files(in: folder)
        guard let boot = parseBootImage(files: candidates) else {
            throw InstallerError.noPayloadFound("Firefox OS固件不包含可读的boot.img.")
        }
        guard let systemSource = candidates.first(where: { $0.lastPathComponent.lowercased() == "system.img" && !$0.hasDirectoryPath })
            ?? largest(candidates, extensions: ["img"], excludingNames: ["boot.img", "recovery.img", "userdata.img"]) else {
            throw InstallerError.noPayloadFound("Firefox OS固件不包含system.img.")
        }
        let systemDestination = directory.appendingPathComponent("system.img")
        progress?(0.1, "读取boot.img和system.img")
        try adoptDisk(systemSource, to: systemDestination, log: log)
        if AndroidSparseImage.isSparse(systemDestination) {
            log("系统镜像稀少. 正在转换为原始...")
            let raw = directory.appendingPathComponent("system-raw.img")
            try? FileManager.default.removeItem(at: raw)
            try AndroidSparseImage.convert(systemDestination, to: raw)
            try FileManager.default.removeItem(at: systemDestination)
            try FileManager.default.moveItem(at: raw, to: systemDestination)
            log("Sparse 图像转换为原始。")
        }
        // Only the boot files stay. recovery.img, the flash tools and the
        // unpacked folder are not needed after the boot files are adopted.
        if FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.removeItem(at: folder)
        }
        let notes = [
            "Firefox OS 1.3 为Alcatel One Touch Fire (hamachi)的原厂固件,来自社区 互联网档案馆的存檔,存档日期2015 Venezuela stockROM. ePhone检查归档的MD5,不是卖家. Mozilla停止Firefox OS,供应商的固件条款适用.",
            "内核和拉盘来自boot.img.MBsystem.img是主磁盘,userdata.qcow2持有应用数据. ARM引擎上的手机靴带有皮层-a15CPU和2个核心.",
            "客户机内存来自客户机内存滑轮(512MB到4GB),受可用内存空间iOS给ePhone的限制. 首个启动在解译器下需要额外时间;StikDebugJIT加速."
        ]
        progress?(0.9, "写入启动清单")
        return try directBootManifest(instance: instance,
                                      bootImage: boot.image,
                                      bootImageName: boot.url.lastPathComponent,
                                      systemDiskName: "system.img",
                                      directory: directory,
                                      catalogItem: catalogItem,
                                      cpu: "cortex-a15",
                                      displayWidth: 320,
                                      displayHeight: 480,
                                      notes: notes,
                                      log: log)
    }

    /// Installs the Amazon Fire OS 8.3.3.8 update for the Fire HD 10 (13th
    /// Gen). The update is a block OTA: the kernel and ramdisk come from
    /// boot.img and the raw system.img is rebuilt on the phone from
    /// system.transfer.list and the Brotli-compressed system.new.dat.br.
    private static func installAmazon(instance: VirtualPhoneInstance,
                                      catalogItem: FirmwareCatalogItem?,
                                      directory: URL,
                                      files: [URL],
                                      log: (String) -> Void,
                                      progress: ((Double, String) -> Void)?,
                                      isCancelled: (() -> Bool)?) throws -> DeviceManifest {
        let folder = directory.appendingPathComponent(FirmwareCatalog.amazonFireOS.plainFolder)
        let candidates = files + ArchiveExtractor.files(in: folder)
        guard let boot = parseBootImage(files: candidates) else {
            throw InstallerError.noPayloadFound("Fire OS更新不包含可读boot.img.")
        }
        guard let transferList = candidates.first(where: { $0.lastPathComponent.lowercased() == "system.transfer.list" && !$0.hasDirectoryPath }) else {
            throw InstallerError.noPayloadFound("Fire OS更新不包含系统. transfer.list.")
        }
        guard let brotli = candidates.first(where: { $0.lastPathComponent.lowercased() == "system.new.dat.br" && !$0.hasDirectoryPath }) else {
            throw InstallerError.noPayloadFound("Fire OS更新不包含系统. new.dat.br.")
        }
        let systemDestination = directory.appendingPathComponent("system.img")
        log("亚马逊:从系统. transfer.list and system. new.dat.br重建system.img...")
        try buildSystemImage(transferList: transferList,
                             brotliData: brotli,
                             destination: systemDestination,
                             log: log,
                             progress: progress,
                             isCancelled: isCancelled)
        // The update payload (1.4 GB of OTA files) is not needed after the
        // raw system image and the boot files are ready.
        if FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.removeItem(at: folder)
        }
        let notes = [
            "Fire OS 8.3.3.8 for the Fire HD 10 (13th Gen),来自亚马逊更新服务器的真实块更新(1.4GB). ePhone检查了SHA-256,不是卖家. 亚马逊条款适用.",
            "ePhone解开手机更新:内核和ramdisk来自boot.img,system.img从系统重建. Transfer. 列表和 Brotli 系统数据。userdata.qcow2持有应用数据. ARM发动机上的手机靴带有皮层-a57CPU和2个核心.",
            "客户机内存来自客户机内存滑轮(512MB到4GB),受可用内存空间iOS给ePhone的限制. 首个启动在解译器下需要额外时间;StikDebugJIT加速."
        ]
        progress?(0.9, "写入启动清单")
        return try directBootManifest(instance: instance,
                                      bootImage: boot.image,
                                      bootImageName: boot.url.lastPathComponent,
                                      systemDiskName: "system.img",
                                      directory: directory,
                                      catalogItem: catalogItem,
                                      cpu: "cortex-a57",
                                      displayWidth: 1920,
                                      displayHeight: 1200,
                                      notes: notes,
                                      log: log)
    }

    /// One parsed transfer command: [begin, end) block ranges.
    private struct TransferCommand {
        let name: String
        let ranges: [(UInt64, UInt64)]
    }

    private static func parseTransferList(_ text: String) throws -> (version: Int, totalBlocks: UInt64, commands: [TransferCommand]) {
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 2, let version = Int(lines[0]), let totalBlocks = UInt64(lines[1]),
              version >= 1, version <= 4, totalBlocks > 0 else {
            throw InstallerError.diskCreationFailed("system.transfer.list有一个不支持的标题.")
        }
        var index = version >= 2 ? 4 : 2
        guard index <= lines.count else {
            throw InstallerError.diskCreationFailed("系统 传输列表太短。")
        }
        var commands: [TransferCommand] = []
        while index < lines.count {
            let line = lines[index]
            index += 1
            if line.isEmpty { continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            let name = parts[0]
            // Range continuation lines start with a digit and belong to the
            // previous command in blockimg v1 lists; this parser reads the
            // single-token range set used by v1 to v4 full updates.
            if name.first?.isNumber == true { continue }
            guard ["new", "zero", "erase"].contains(name), parts.count >= 2 else {
                throw InstallerError.diskCreationFailed("system.transfer.list使用不支持的命令\"\(name)\".")
            }
            let numbers = parts[1].split(separator: ",").compactMap { UInt64($0) }
            guard numbers.count >= 1, numbers.count == Int(numbers[0]) + 1, numbers.count % 2 == 1 else {
                throw InstallerError.diskCreationFailed("system. transfer.list的块范围损坏。")
            }
            var ranges: [(UInt64, UInt64)] = []
            var cursor = 1
            while cursor + 1 < numbers.count {
                let begin = numbers[cursor], end = numbers[cursor + 1]
                if end > begin { ranges.append((begin, end)) }
                cursor += 2
            }
            commands.append(TransferCommand(name: name, ranges: ranges))
        }
        return (version, totalBlocks, commands)
    }

    private static func buildSystemImage(transferList: URL,
                                         brotliData: URL,
                                         destination: URL,
                                         log: (String) -> Void,
                                         progress: ((Double, String) -> Void)?,
                                         isCancelled: (() -> Bool)?) throws {
        let text: String
        do {
            text = try String(contentsOf: transferList, encoding: .utf8)
        } catch {
            throw InstallerError.diskCreationFailed("系统. transfer.list 无法读取:\(error.localizedDescription)")
        }
        let parsed = try parseTransferList(text)
        let blockSize: UInt64 = 4096
        var maxEnd: UInt64 = parsed.totalBlocks
        var newBlocks: UInt64 = 0
        for command in parsed.commands {
            for (begin, end) in command.ranges {
                maxEnd = max(maxEnd, end)
                if command.name == "new" { newBlocks += end - begin }
            }
        }
        guard newBlocks > 0, maxEnd <= 64 * 1024 * 64 else {
            throw InstallerError.diskCreationFailed("system.transfer.list描述了一个空的或超大小的系统镜像.")
        }
        let outputSize = maxEnd * blockSize
        let free = AppPaths.freeSpaceBytes()
        if free > 0, free < Int64(outputSize) {
            throw ArchiveError.noSpaceNeeded(requiredBytes: Int64(outputSize), freeBytes: free)
        }
        log("Fire OS系统镜像:\(parsed.commands.count)区块命令,\(maxEnd)区块(\(ByteCountFormatter.string(fromByteCount: Int64(outputSize), countStyle: .file))).")

        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            try manager.removeItem(at: destination)
        }
        guard manager.createFile(atPath: destination.path, contents: nil, attributes: nil) else {
            throw InstallerError.diskCreationFailed("无法创建system.img。")
        }
        let output: FileHandle
        do {
            output = try FileHandle(forWritingTo: destination)
        } catch {
            throw InstallerError.diskCreationFailed(error.localizedDescription)
        }
        var finished = false
        defer {
            try? output.close()
            if !finished { try? manager.removeItem(at: destination) }
        }

        let reader = try BrotliReader(source: brotliData)
        defer { reader.close() }

        var copiedBlocks: UInt64 = 0
        var lastReported = Date.distantPast
        do {
            for command in parsed.commands {
                if isCancelled?() == true { throw ArchiveError.cancelled }
                guard command.name == "new" else { continue }
                for (begin, end) in command.ranges {
                    if isCancelled?() == true { throw ArchiveError.cancelled }
                    try output.seek(toOffset: begin * blockSize)
                    var remaining = (end - begin) * blockSize
                    while remaining > 0 {
                        if isCancelled?() == true { throw ArchiveError.cancelled }
                        let wanted = Int(min(remaining, 1_048_576))
                        guard let chunk = try reader.readUpTo(wanted) else {
                            throw InstallerError.diskCreationFailed("system.new.dat.br 在转移列表完成前结束.")
                        }
                        try output.write(contentsOf: chunk)
                        remaining -= UInt64(chunk.count)
                    }
                    copiedBlocks += end - begin
                    let now = Date()
                    if now.timeIntervalSince(lastReported) >= 0.25 {
                        lastReported = now
                        let fraction = Double(copiedBlocks) / Double(newBlocks)
                        progress?(min(0.85, 0.1 + fraction * 0.75), "重建system.img——\(Int(fraction * 100))%")
                    }
                }
            }
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw InstallerError.diskCreationFailed("无法写入system.img:\(error.localizedDescription)")
        }
        try output.truncate(atOffset: outputSize)
        finished = true
        log("Fire OS系统镜像重建.")
    }

    // MARK: - Plain files

    /// Installs a user file that has no bootable payload on the Palm or
    /// BlackBerry tile, so it stays as editable files in the phone folder.
    private static func installPlainFiles(instance: VirtualPhoneInstance,
                                          catalogItem: FirmwareCatalogItem?,
                                          directory: URL,
                                          log: (String) -> Void) throws -> DeviceManifest {
        let folder = catalogItem?.plainFolder ?? ""
        let root = folder.isEmpty ? directory : directory.appendingPathComponent(folder)
        guard FileManager.default.fileExists(atPath: root.path) else {
            throw InstallerError.noPayloadFound("下载没有解开。\(folder.isEmpty ? "the device folder" : folder)/.下的预期固件文件")
        }
        let plain = ArchiveExtractor.files(in: root)
        guard !plain.isEmpty else {
            throw InstallerError.noPayloadFound("\(folder)/ 文件夹打开后没有文件。")
        }
        log("\(instance.brand.displayName):\(plain.count)固件文件,位于\(folder)/.之下.")
        let systemName = catalogItem?.guestSystem ?? instance.brand.platformLine
        let notes: [String] = [
            "\(systemName)来自\(catalogItem?.title ?? instance.brand.displayName). ePhone在解包前检查下载校验值.",
            "一切都可以编辑:\(folder)/ 持有无包装的系统文件."
        ]
        return DeviceManifest(primaryDisk: "\(folder)/\(plain.first?.lastPathComponent ?? "")",
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              guestProfile: "plainfiles",
                              bootArguments: nil,
                              machine: "virt",
                              cpu: "cortex-a57",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 720,
                              displayHeight: 1440,
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - Linux

    private static func installLinux(instance: VirtualPhoneInstance,
                                     catalogItem: FirmwareCatalogItem?,
                                     directory: URL,
                                     files: [URL],
                                     log: (String) -> Void) throws -> DeviceManifest {
        guard let payload = largest(files,
                                    extensions: ["qcow2", "img", "raw"],
                                    excludingNames: ["userdata.qcow2"]) else {
            throw InstallerError.noPayloadFound("归档不包含.qcow2或.img Linux磁盘.")
        }
        log("Linux 磁盘:\(payload.lastPathComponent)")

        // Keep the real format in the file name. QEMU chooses its disk driver
        // from this extension, and a raw .img renamed to .qcow2 will not boot.
        let isQcow2 = payload.pathExtension.lowercased() == "qcow2"
        let diskName = isQcow2 ? "system.qcow2" : "system.img"
        let systemDestination = directory.appendingPathComponent(diskName)
        if payload.standardizedFileURL != systemDestination.standardizedFileURL {
            if FileManager.default.fileExists(atPath: systemDestination.path) {
                try FileManager.default.removeItem(at: systemDestination)
            }
            // Move, do not copy: a 6 GB phone disk should not need a second
            // 6 GB while the installer is still running.
            try FileManager.default.moveItem(at: payload, to: systemDestination)
            log("将 Linux 磁盘移至\(diskName)")
        }

        // An imported Linux disk boots through the UEFI firmware that ships
        // inside the app, next to the QEMU core.
        var biosName: String?
        var notes: [String] = []
        if let firmware = Bundle.main.url(forResource: "edk2-aarch64-code", withExtension: "fd") {
            let destination = directory.appendingPathComponent("edk2-aarch64-code.fd")
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: firmware, to: destination)
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                biosName = "edk2-aarch64-code.fd"
                notes.append("此 Linux 磁盘使用UEFI。 第一只启动需要几分钟,尤其是没有JIT.")
                notes.append("该应用增加了QEMU用户-mode网络卡(客机为10.0.2.15,主机为10.0.2.2),Virtio平板电脑和Virtio键盘,因此客机可用触摸,没有网络设置步骤.")
                notes.append("RAM来自手机的GuestRAM设置,由可用内存空间iOS给ePhone封顶. 随时在设置(内存调优)中更改.")
                log("附有UEFI固件.")
            } else {
                throw InstallerError.noPayloadFound("UEFI固件复制失败。 使用QEMU核心安装应用程序.")
            }
        } else {
            throw InstallerError.noPayloadFound("UEFI固件不见了 使用QEMU核心安装应用程序.")
        }

        let userDataURL = directory.appendingPathComponent("userdata.qcow2")
        let userDataSize = Int64(max(instance.storageGB, 1)) * gigabyte
        try DiskImageFactory.createQCOW2Disk(at: userDataURL, virtualSizeBytes: userDataSize)
        log("创建了userdata.qcow2(\(instance.storageGB)GB虚拟).")

        return DeviceManifest(primaryDisk: diskName,
                              userDataDisk: "userdata.qcow2",
                              snapshotDisk: "userdata.qcow2",
                              kernel: nil,
                              ramdisk: nil,
                              bios: biosName,
                              bootArguments: nil,
                              machine: instance.brand.qemuMachine,
                              cpu: instance.brand.architecture.defaultCPU,
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 720,
                              displayHeight: 1440,
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - iPhone

    private static func installIPSW(instance: VirtualPhoneInstance,
                                    catalogItem: FirmwareCatalogItem?,
                                    directory: URL,
                                    files: [URL],
                                    log: (String) -> Void) throws -> DeviceManifest {
        let plan = try buildRestorePlan(directory: directory, files: files, log: log)

        let nandURL = directory.appendingPathComponent("nand.img")
        let nandSize = Int64(max(instance.storageGB, 4)) * gigabyte
        try DiskImageFactory.createSparseRawDisk(at: nandURL, sizeBytes: nandSize)
        log("创建了nand.img(\(instance.storageGB)GB稀疏的NAND).")

        var notes = ["IPSW的修复计划不是一个可以启动的NAND. 在Boot之前需要真正的IPSW恢复."]
        notes.append(contentsOf: plan.notes)
        if plan.components["LLB"] == nil {
            notes.append("在IPSW中找不到LLB. 检查 BuildManifest 路径。")
        }
        if plan.rootFilesystemDMG == nil {
            notes.append("IPSW中找不到根文件系统 DMG。")
        }

        return DeviceManifest(primaryDisk: "nand.img",
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              bootArguments: nil,
                              machine: "iPhone",
                              cpu: "arm1176",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: Int(instance.brand.defaultDisplaySize.width),
                              displayHeight: Int(instance.brand.defaultDisplaySize.height),
                              notes: notes,
                              installedAt: Date())
    }

    /// Parses BuildManifest.plist and records the LLB / iBoot / kernelcache / DMG
    /// paths that the qemu-ios restore initializer consumes.
    private static func buildRestorePlan(directory: URL,
                                         files: [URL],
                                         log: (String) -> Void) throws -> IPSWRestorePlan {
        var notes: [String] = []
        let manifestURL = files.first { $0.lastPathComponent == "BuildManifest.plist" }

        var components: [String: String] = [:]
        var identityName: String?
        var manifestRelativePath: String?

        if let manifestURL = manifestURL {
            manifestRelativePath = relativePath(of: manifestURL, in: directory)
            if let data = try? Data(contentsOf: manifestURL),
               let plist = try? PropertyListSerialization.propertyList(from: data,
                                                                       options: [],
                                                                       format: nil),
               let root = plist as? [String: Any] {
                let identities = root["BuildIdentities"] as? [[String: Any]] ?? []
                let identity = identities.first
                identityName = (identity?["Info"] as? [String: Any])?["ProductBuildVersion"] as? String
                if let identityManifest = identity?["Manifest"] as? [String: Any] {
                    for (key, value) in identityManifest {
                        guard let entry = value as? [String: Any],
                              let info = entry["Info"] as? [String: Any],
                              let path = info["Path"] as? String else {
                            continue
                        }
                        if let file = files.first(where: { $0.lastPathComponent == (path as NSString).lastPathComponent }) {
                            components[key] = relativePath(of: file, in: directory)
                        }
                    }
                    log("读取BuildManifest.plist:\(components.count)组件映射.")
                }
            } else {
                notes.append("BuildManifest.plist存在,但无法解码.")
            }
        } else {
            notes.append("IPSW里没有BuildManifest.plist.")
        }

        let dmg = largest(files, extensions: ["dmg"], excludingNames: [])
        let plan = IPSWRestorePlan(buildManifest: manifestRelativePath,
                                   identity: identityName,
                                   components: components,
                                   rootFilesystemDMG: dmg.flatMap { relativePath(of: $0, in: directory) },
                                   notes: notes,
                                   generatedAt: Date())

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(plan)
        try data.write(to: directory.appendingPathComponent("restore-plan.json"), options: .atomic)
        log("编写restore-plan.json(LLB / iBoot / 内核切片 / DMG).")
        return plan
    }

    // MARK: - Windows Phone

    private static func installWindowsPhone(instance: VirtualPhoneInstance,
                                            catalogItem: FirmwareCatalogItem?,
                                            directory: URL,
                                            files: [URL],
                                            log: (String) -> Void) throws -> DeviceManifest {
        guard let payload = largest(files, extensions: ["vhd", "vhdx"], excludingNames: []) else {
            throw InstallerError.noPayloadFound("存档不包含.vhd或.vhdx磁盘. 生的 .img 不是 Windows 磁盘。")
        }

        let isVHDX = payload.pathExtension.lowercased() == "vhdx"
        let osDiskName = isVHDX ? "os.vhdx" : "os.vhd"
        let osDisk = directory.appendingPathComponent(osDiskName)
        if payload.standardizedFileURL != osDisk.standardizedFileURL {
            if FileManager.default.fileExists(atPath: osDisk.path) {
                try FileManager.default.removeItem(at: osDisk)
            }
            // Move, not copy: the Windows disk is several gigabytes and the
            // phone needs the free space for QEMU. Copy only when a move fails.
            do {
                try FileManager.default.moveItem(at: payload, to: osDisk)
            } catch {
                try FileManager.default.copyItem(at: payload, to: osDisk)
                try? FileManager.default.removeItem(at: payload)
            }
        }
        // QEMU must open the Windows disk read-write. A file imported from
        // Files can keep a read-only mode, so make the copied disk writable.
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: osDisk.path)
        log("随附Windows Phone磁盘为\(osDiskName).")

        // The Windows Phone tile has one preset: Windows 10 Mobile 14393 is
        // x86. The x86 core supplies SeaBIOS, std VGA and the e1000 option ROM
        // from its bundled pcbios folder. No UEFI image is needed, and the VHD
        // is the only boot file. A 32-bit ARM Windows VHD is a PC-only recipe
        // (it needs a TrustZone-patched QEMU build), so it is refused clearly.
        guard catalogItem?.guestArchitecture == .x86 else {
            throw InstallerError.noPayloadFound("Windows Phone使用x86 Windows 10移动预设. 一个32位的ARM VHD是一个PC配方,在这个卡片上不支持.")
        }
        let notes = [
            "Windows 10 Mobile building 14393 (x86) from a community 互联网档案馆 微软模拟磁盘的ZIP. ePhone 不托管文件。 微软的许可申请.",
            "ePhone以q35,Core 2 Duo,2个核心,1536MBRAM默认运行于x86核心上(1至2个GB在滑动器中),一个IDE磁盘,std VGA,USB平板电脑和一个e1000网络卡.",
            "它向Windows 10 Mobile Start屏幕(1024 × 768)穿靴. 第一个启动在解释器下需要额外时间;StikDebugJIT加速.",
            "VHD是动态的:它开始于2.9GB,虚拟尺寸为10GB. Windows写作时会长出它,因此保持它的空闲空间. 存储滑块不会调整大小。"
        ]
        log("Windows x86:\(osDiskName)为x86核心(q35)准备.")
        return DeviceManifest(primaryDisk: osDiskName,
                              userDataDisk: nil,
                              snapshotDisk: nil,
                              kernel: nil,
                              ramdisk: nil,
                              bios: nil,
                              guestProfile: "windows-x86",
                              bootArguments: nil,
                              machine: "q35",
                              cpu: "core2duo",
                              extraQEMUArgs: catalogItem?.qemuArgs ?? [],
                              displayWidth: 1024,
                              displayHeight: 768,
                              notes: notes,
                              installedAt: Date())
    }

    // MARK: - Helpers

    private static func largest(_ files: [URL],
                                extensions: [String],
                                excludingNames: [String]) -> URL? {
        files
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .filter { !excludingNames.contains($0.lastPathComponent.lowercased()) }
            .filter { !$0.hasDirectoryPath }
            .sorted { ArchiveExtractor.fileSize($0) > ArchiveExtractor.fileSize($1) }
            .first
    }

    private static func relativePath(of url: URL, in directory: URL) -> String {
        let base = directory.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        guard path.hasPrefix(prefix) else { return url.lastPathComponent }
        var relative = String(path.dropFirst(base.count))
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }
        return relative
    }
}

// MARK: - Brotli reader

/// Streaming Brotli decoder for the Fire OS `system.new.dat.br` data. It reads
/// the compressed file in 1 MB chunks and hands out decompressed bytes on
/// demand, so the multi-GB system image never sits in memory.
private final class BrotliReader {
    private let handle: FileHandle
    private var stream: compression_stream
    /// compression_stream has no zero-argument initialiser in Swift. Its
    /// pointer fields are replaced before any decode call, so one small
    /// placeholder buffer is enough to build the value.
    private let placeholder: UnsafeMutablePointer<UInt8> = {
        let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        pointer.initialize(to: 0)
        return pointer
    }()
    private var initialized = false
    private let outputBufferSize = 1_048_576
    private var outputBuffer: [UInt8]
    private var pending = Data()
    private var pendingOffset = 0
    private var finished = false

    init(source: URL) throws {
        handle = try FileHandle(forReadingFrom: source)
        outputBuffer = [UInt8](repeating: 0, count: outputBufferSize)
        stream = compression_stream(dst_ptr: placeholder,
                                    dst_size: 0,
                                    src_ptr: UnsafePointer(placeholder),
                                    src_size: 0,
                                    state: nil)
        let status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_BROTLI)
        guard status == COMPRESSION_STATUS_OK else {
            try? handle.close()
            throw InstallerError.diskCreationFailed("布罗特利解码器无法启动。")
        }
        initialized = true
    }

    deinit {
        close()
        placeholder.deinitialize(count: 1)
        placeholder.deallocate()
    }

    func close() {
        if initialized {
            compression_stream_destroy(&stream)
            initialized = false
        }
        try? handle.close()
    }

    /// Returns up to `maxBytes` decompressed bytes, or nil at the end.
    func readUpTo(_ maxBytes: Int) throws -> Data? {
        guard maxBytes > 0 else { return nil }
        while true {
            if pendingOffset < pending.count {
                let take = min(pending.count - pendingOffset, maxBytes)
                let result = pending.subdata(in: pendingOffset..<(pendingOffset + take))
                pendingOffset += take
                if pendingOffset >= pending.count {
                    pending = Data()
                    pendingOffset = 0
                }
                return result
            }
            if finished { return nil }
            _ = try pump()
        }
    }

    /// Decodes one input chunk into `pending`.
    private func pump() throws -> Int {
        if finished { return 0 }
        let chunk: Data
        do {
            chunk = try handle.read(upToCount: 1_048_576) ?? Data()
        } catch {
            throw InstallerError.diskCreationFailed("无法读取 system.new.dat.br:\(error.localizedDescription)")
        }
        let isEOF = chunk.isEmpty
        let flags: Int32 = isEOF ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
        var producedTotal = 0
        var streamEnded = false

        try chunk.withUnsafeBytes { raw in
            try withUnsafePointer(to: UInt8(0)) { dummy in
                stream.src_ptr = chunk.isEmpty ? dummy : raw.bindMemory(to: UInt8.self).baseAddress!
                stream.src_size = chunk.count
                while true {
                    let (status, produced): (compression_status, Int) = try outputBuffer.withUnsafeMutableBytes { dst in
                        stream.dst_ptr = dst.bindMemory(to: UInt8.self).baseAddress!
                        let capacity = dst.count
                        stream.dst_size = capacity
                        let result = compression_stream_process(&stream, flags)
                        let count = capacity - stream.dst_size
                        if count > 0 {
                            // Read the bytes from the buffer pointer, not from
                            // outputBuffer: the array is borrowed right now.
                            pending.append(contentsOf: dst[0..<count])
                        }
                        return (result, count)
                    }
                    producedTotal += produced
                    if status == COMPRESSION_STATUS_END {
                        streamEnded = true
                        finished = true
                        return
                    }
                    if status == COMPRESSION_STATUS_ERROR {
                        throw InstallerError.diskCreationFailed("system.new.dat.br 损坏与否 Brotli数据.")
                    }
                    if stream.src_size == 0 { break }
                }
            }
        }
        if streamEnded { return producedTotal }
        if isEOF {
            // No more input. Stop when the final flush produced nothing, so a
            // truncated file never loops forever.
            if producedTotal == 0 { finished = true }
        }
        return producedTotal
    }
}
