//
//  QEMUCoreSupport.swift
//  ePhone
//
//  Reports where the app looks for a QEMU core, imports a core the user picks
//  from Files, and asks the bridge to load it.
//
//  iOS rejects executable code that is not signed with the app's certificate.
//  The in-app import is for devices that allow it (for example TrollStore);
//  a normal install needs the core inside the signed app bundle.
//

import Foundation

/// One core search result for a brand.
struct QEMUCoreReport: Equatable {
    let brand: PhoneBrand
    let binaryName: String
    let jitEnabled: Bool
    let expectedFileName: String
    let fallbackFileName: String
    let searchDirectories: [URL]
    let foundFileName: String?
    let foundPath: String?
    let loadedCorePath: String
    let bridgeReportsCore: Bool
    let foundInBundle: Bool
    let loadedMatchesBrand: Bool

    var isFileFound: Bool {
        foundPath != nil
    }

    /// A core can boot this brand only after it has loaded successfully.
    /// A file in the app bundle is a candidate until the app tests it.
    var isAvailable: Bool {
        loadedMatchesBrand
    }

    var expectedFileNames: [String] {
        expectedFileName == fallbackFileName ? [expectedFileName] : [expectedFileName, fallbackFileName]
    }

    var statusTitle: String {
        if !brand.hasShippedCore {
            return "核心不在这栋楼里"
        }
        if loadedMatchesBrand {
            return "核心已装入"
        }
        if bridgeReportsCore {
            return "为其它模式装入核心"
        }
        if foundInBundle {
            return "核心已安装"
        }
        if isFileFound {
            return "已找到核心文件"
        }
        return "找不到核心"
    }

    var statusDetail: String {
        if !brand.hasShippedCore {
            return brand.coreUnavailableReason ?? "此构建没有\(brand.displayName)的核心."
        }
        if loadedMatchesBrand {
            return loadedCorePath.isEmpty ? (foundPath ?? "") : loadedCorePath
        }
        if bridgeReportsCore {
            return "一个核心被加载到另一个手机或模式. 接下来的启动加载右核."
        }
        if foundInBundle {
            return "应用程序在Boot上加载了这个核心. 测试只是一个检查。"
        }
        if isFileFound {
            return "此设备上存在一个核心文件。 应用装在Boot上."
        }
        return "这个应用程序捆绑没有QEMU引擎. 在添加核心之前不能启动 Boot。"
    }

    var jitLabel: String {
        if !brand.hasShippedCore {
            return "未内置"
        }
        if loadedMatchesBrand {
            return ephone_qemu_interpreter_core() == 1 ? "解释器构建" : "JIT 构建"
        }
        if let foundFileName = foundFileName {
            return foundFileName.contains("-jit") ? "JIT 构建" : "解释器构建"
        }
        return "未加载"
    }
}

enum QEMUCoreError: LocalizedError {
    case notACore(String, String)
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .notACore(let name, let expected):
            return "\(name)不是此手机的QEMU核心. 选择\(expected)."
        case .copyFailed(let detail):
            return "无法复制核心文件:\(detail)"
        }
    }
}

/// The phone and architecture that the core banner and Core Setup should
/// show: the first shipped phone whose core is missing, otherwise the first
/// shipped phone. With no phones it reports whether any core is present.
struct CoreSetupTarget {
    let brand: PhoneBrand
    let architecture: PhoneArchitecture
    let installed: Bool
}

enum QEMUCoreSupport {
    /// Serialises core load, import and the load-to-start pair. Two core
    /// loads at once (a Core Setup test while Boot starts) could otherwise
    /// replace the function pointers between loading and starting a machine.
    private static let bridgeLock = NSRecursiveLock()

    /// Takes the core bridge lock for a whole load-and-start sequence. Always
    /// pair with `unlockCoreBridge()`.
    static func lockCoreBridge() {
        bridgeLock.lock()
    }

    static func unlockCoreBridge() {
        bridgeLock.unlock()
    }

    /// The name the bridge tries first for the current JIT state.
    static func expectedFileName(for brand: PhoneBrand,
                                 architecture: PhoneArchitecture? = nil,
                                 jitEnabled: Bool = JITDetector.current().isActive) -> String {
        let base = (architecture ?? brand.architecture).qemuBinaryName
        return "lib\(base)\(jitEnabled ? "-jit" : "-interp").dylib"
    }

    /// The shared name the bridge tries after the JIT-specific name.
    static func fallbackFileName(for brand: PhoneBrand,
                                 architecture: PhoneArchitecture? = nil) -> String {
        "lib\((architecture ?? brand.architecture).qemuBinaryName).dylib"
    }

    /// Strips a bundled-copy suffix (-copy2, -copy3, ...) so a core loaded
    /// from a fresh copy still matches the brand and JIT state.
    static func baseCoreFileName(_ name: String) -> String {
        let suffix = ".dylib"
        guard name.hasSuffix(suffix) else { return name }
        let stem = String(name.dropLast(suffix.count))
        if let range = stem.range(of: "-copy", options: .backwards) {
            let number = stem[range.upperBound...]
            if !number.isEmpty, number.allSatisfy({ $0.isNumber }) {
                return String(stem[..<range.lowerBound]) + suffix
            }
        }
        return name
    }

    /// Every folder QEMUBridge.m searches, in the same order.
    static func searchDirectories() -> [URL] {
        let bundle = Bundle.main
        var directories: [URL] = []

        if let privateFrameworks = bundle.privateFrameworksPath {
            directories.append(URL(fileURLWithPath: privateFrameworks, isDirectory: true))
        }
        directories.append(bundle.bundleURL.appendingPathComponent("Frameworks", isDirectory: true))
        if let resources = bundle.resourceURL {
            directories.append(resources)
            directories.append(resources.appendingPathComponent("qemu", isDirectory: true))
        }
        directories.append(URL(fileURLWithPath: "/usr/lib", isDirectory: true))
        directories.append(URL(fileURLWithPath: "/usr/local/lib", isDirectory: true))
        directories.append(AppPaths.documents.appendingPathComponent("cores", isDirectory: true))
        directories.append(AppPaths.documents)

        var seen = Set<String>()
        return directories.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    static func report(for brand: PhoneBrand,
                       architecture: PhoneArchitecture? = nil,
                       jitEnabled: Bool? = nil) -> QEMUCoreReport {
        let jit = jitEnabled ?? JITDetector.current().isActive
        let arch = architecture ?? brand.architecture
        let expected = expectedFileName(for: brand, architecture: arch, jitEnabled: jit)
        let fallback = fallbackFileName(for: brand, architecture: arch)
        let directories = searchDirectories()
        let loaded = String(cString: ephone_qemu_core_path())
        let bridgeCore = ephone_qemu_core_available() == 1

        var foundName: String?
        var foundPath: String?
        for name in [expected, fallback] where foundPath == nil {
            for directory in directories {
                let candidate = directory.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    foundName = name
                    foundPath = candidate.path
                    break
                }
            }
        }
        let loadedName = (loaded as NSString).lastPathComponent
        let loadedBaseName = baseCoreFileName(loadedName)
        if foundPath == nil, !loaded.isEmpty, [expected, fallback].contains(loadedBaseName),
           FileManager.default.fileExists(atPath: loaded) {
            foundPath = loaded
            foundName = loadedName
        }

        let loadedMatchesBrand = bridgeCore && [expected, fallback].contains(loadedBaseName)
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        let bundlePrefix = bundlePath.hasSuffix("/") ? bundlePath : bundlePath + "/"
        let foundNameMatches = foundName.map { [expected, fallback].contains(baseCoreFileName($0)) } ?? false
        let foundInBundle = foundNameMatches && (foundPath?.hasPrefix(bundlePrefix) ?? false)

        return QEMUCoreReport(brand: brand,
                              binaryName: arch.qemuBinaryName,
                              jitEnabled: jit,
                              expectedFileName: expected,
                              fallbackFileName: fallback,
                              searchDirectories: directories,
                              foundFileName: foundName,
                              foundPath: foundPath,
                              loadedCorePath: loaded,
                              bridgeReportsCore: bridgeCore,
                              foundInBundle: foundInBundle,
                              loadedMatchesBrand: loadedMatchesBrand)
    }

    /// True when a core for the active JIT state can serve a brand.
    static func hasAnyCore(jitEnabled: Bool? = nil) -> Bool {
        let jit = jitEnabled ?? JITDetector.current().isActive
        for brand in [PhoneBrand.android, .linux, .windowsPhone] {
            let architectures: [PhoneArchitecture]
            switch brand {
            case .windowsPhone:
                architectures = [.arm32, .x86]
            case .linux:
                // The Linux tile also runs the x86 VM presets (Ubuntu Touch,
                // LuneOS) and imported x86 disks.
                architectures = [.aarch64, .x86]
            default:
                architectures = [brand.architecture]
            }
            for architecture in architectures {
                let coreReport = report(for: brand, architecture: architecture, jitEnabled: jit)
                if coreReport.isAvailable || coreReport.isFileFound {
                    return true
                }
            }
        }
        return false
    }

    /// The core target shown in the Library banner and the Settings tab. Both
    /// screens use this one helper so their status never disagrees.
    static func setupTarget(for instances: [VirtualPhoneInstance]) -> CoreSetupTarget {
        let shipped = instances.filter { $0.brand.hasShippedCore }
        var firstShipped: CoreSetupTarget?
        var checked = Set<String>()
        for instance in shipped {
            let manifest = DeviceManifest.load(from: instance.directoryURL)
            let architecture = manifest?.resolvedArchitecture(for: instance.brand) ?? instance.brand.architecture
            let key = "\(instance.brand.rawValue)-\(architecture.rawValue)"
            if !checked.insert(key).inserted { continue }
            let coreReport = report(for: instance.brand, architecture: architecture)
            let installed = coreReport.isAvailable || coreReport.isFileFound
            let target = CoreSetupTarget(brand: instance.brand, architecture: architecture, installed: installed)
            if !installed { return target }
            if firstShipped == nil { firstShipped = target }
        }
        if let firstShipped = firstShipped { return firstShipped }
        // A library with only iPhone phones runs S5LBox and needs no QEMU core.
        if !instances.isEmpty {
            return CoreSetupTarget(brand: .linux, architecture: .aarch64, installed: true)
        }
        return CoreSetupTarget(brand: .linux, architecture: .aarch64, installed: hasAnyCore())
    }

    /// Copies a user-picked dylib into Documents/cores so the bridge can find
    /// it. Only a core whose name matches this phone's architecture is
    /// accepted, so a wrong-architecture file can never look ready.
    @discardableResult
    static func importCore(from source: URL,
                           for brand: PhoneBrand,
                           architecture: PhoneArchitecture? = nil) throws -> URL {
        bridgeLock.lock()
        defer { bridgeLock.unlock() }
        // Refresh the JIT probe so the report and the bridge see the cores
        // that are on the device right now.
        ephone_qemu_reset_jit_probe()
        let name = source.lastPathComponent
        let base = (architecture ?? brand.architecture).qemuBinaryName
        let jitName = "lib\(base)-jit.dylib"
        let interpName = "lib\(base)-interp.dylib"
        let plainName = "lib\(base).dylib"
        guard name.hasSuffix(".dylib"), name.hasPrefix("libqemu-system-"),
              [jitName, interpName, plainName].contains(name) else {
            throw QEMUCoreError.notACore(name, "\(jitName),\(interpName)或\(plainName).")
        }

        let didAccess = source.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                source.stopAccessingSecurityScopedResource()
            }
        }

        let directory = AppPaths.documents.appendingPathComponent("cores", isDirectory: true)
        // The picker hands back a temporary copy in the app's tmp folder.
        // Remove only that copy when the import ends, so a core file the user
        // keeps in Files (Documents is shared) is never lost. Resolve
        // symlinks: picker URLs often use /private/var while
        // NSTemporaryDirectory() starts with /var.
        let temporaryPrefix = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
        let prefix = temporaryPrefix.hasSuffix("/") ? temporaryPrefix : temporaryPrefix + "/"
        let fromTemporary = source.resolvingSymlinksInPath().path.hasPrefix(prefix)
        defer {
            if fromTemporary {
                try? FileManager.default.removeItem(at: source)
            }
        }
        do {
            try AppPaths.ensureDirectory(directory)
            AppPaths.excludeFromBackup(directory)
            let destination = directory.appendingPathComponent(name)
            let staging = directory.appendingPathComponent(".import-\(UUID().uuidString).tmp")
            let backup = directory.appendingPathComponent(".previous-\(UUID().uuidString).tmp")
            // Copy to a staging file first, then swap it into place. A failed
            // copy leaves any core that was already imported untouched.
            do {
                try FileManager.default.copyItem(at: source, to: staging)
            } catch {
                try? FileManager.default.removeItem(at: staging)
                throw error
            }
            let hadOld = FileManager.default.fileExists(atPath: destination.path)
            do {
                if hadOld {
                    try FileManager.default.moveItem(at: destination, to: backup)
                }
                do {
                    try FileManager.default.moveItem(at: staging, to: destination)
                } catch {
                    if hadOld {
                        try? FileManager.default.moveItem(at: backup, to: destination)
                    }
                    throw error
                }
                if hadOld {
                    try? FileManager.default.removeItem(at: backup)
                }
            } catch {
                try? FileManager.default.removeItem(at: staging)
                throw error
            }
            // The new file may be a JIT core. Rescan so the next JIT check
            // and core report see it without an app restart.
            ephone_qemu_reset_jit_probe()
            return destination
        } catch {
            throw QEMUCoreError.copyFailed(error.localizedDescription)
        }
    }

    /// Asks the bridge to dlopen the matching core from its search paths.
    static func loadCore(for brand: PhoneBrand,
                         architecture: PhoneArchitecture? = nil) -> (success: Bool, message: String) {
        bridgeLock.lock()
        defer { bridgeLock.unlock() }
        // A core placed in Documents/cores after launch must count right away.
        ephone_qemu_reset_jit_probe()
        let jit = JITDetector.current().isActive
        let binaryName = (architecture ?? brand.architecture).qemuBinaryName
        let loaded = binaryName.withCString { ephone_qemu_load_core($0, jit ? 1 : 0) }
        let message = String(cString: ephone_qemu_last_error())
        guard loaded == 1 else {
            return (false, message)
        }
        guard ephone_qemu_has_framebuffer() == 1 else {
            ephone_qemu_unload_core()
            return (false, "核心已加载，但缺少画面复制接口（ephone_qemu_copy_frame）。ePhone 无法安全显示其屏幕，因此已卸载该核心。\(message)")
        }
        return (true, message)
    }
}
