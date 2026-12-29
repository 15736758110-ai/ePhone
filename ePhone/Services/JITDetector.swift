//
//  JITDetector.swift
//  ePhone
//
//  Detects whether executable memory (JIT) is available for the QEMU core and
//  reads the signature state that StikDebug needs.
//

import Foundation

/// A snapshot of the process debug, JIT and signing state.
struct JITStatus: Equatable {
    let isActive: Bool
    let isDebugged: Bool
    let hasExecutableMemory: Bool
    /// True when a JIT QEMU core (-jit.dylib) is bundled with the app.
    let hasJITCore: Bool
    /// True when this app session already holds a prepared JIT region. The
    /// region stays usable after StikDebug detaches, so later boots use JIT.
    let hasJitRegion: Bool
    let secureKernelEnabled: Bool
    let summary: String
    let signing: SigningInfo

    /// Short badge shown in the library and the HUD. JIT is "on" when the
    /// app has a JIT core and either a debugger is attached or this session
    /// already holds a prepared JIT region.
    var badgeText: String {
        isActive ? "JIT 已开启" : "JIT 已关闭"
    }

    /// True when the JIT core has to ask StikDebug for its executable region.
    var usesStikDebugGrant: Bool {
        isActive && !hasExecutableMemory && !hasJitRegion
    }

    /// Plain heading used by the JIT sheet.
    var titleText: String {
        isActive ? "JIT 已开启" : "JIT 已关闭"
    }

    var subtitleText: String {
        if isActive {
            if hasJitRegion && !isDebugged {
                return "JIT内存为本应用会话准备."
            }
            if isDebugged {
                return "调试器附着——ePhone将尝试JIT核心."
            }
            return "JIT内存为本应用会话准备."
        }
        if isDebugged {
            return "调试器附着- 此构建中没有JIT核心"
        }
        return "JIT关闭——不附带调试器."
    }

    /// Longer explanation shown in the info panel.
    var detailText: String {
        if isActive {
            if hasJitRegion {
                return "一个已准备好的JIT内存区域已准备就绪,准备进行这个应用会话. ePhone加载JITQEMU核心并运行TCGJIT,后来启动甚至在StikDebug调试后再使用同一区域. 在全面app重启后,再次启用JIT. 如果JIT核心无法启动,ePhone会回到解释核心."
            }
            if hasExecutableMemory {
                return "调试器被附加, 可执行的内存可写。 ePhone装入JITQEMU核心并运行TCGJIT. 如果JIT核心无法启动,ePhone会回到解释核心."
            }
            return "附带一个调试器,此构建有一个JITQEMU核心. 在没有TXM的设备上使用Xcode或另一个调试器,核心可以自行进行可执行映射. 在TXM设备上,它通过Universal.js脚本向StikDebug请求可执行内存:在下面的StikDebug(或指定通用的.js到Stikdebug的ePhone),保持Stikdebug打开,然后返回ePhone. StikDebug在区域准备好后进行调试;ePhone将区域重新用于后期的启动. 如果无法进行映射,JIT核心会回到解释核心."
        }
        if isDebugged {
            return "附加了调试器,但此构建没有JITQEMU核心. ePhone使用解释器核心."
        }
        if hasExecutableMemory {
            return "可执行模块测试通过,但没有附加调试器,因此JIT关闭. 没有调试器 ePhone 使用解释器核心."
        }
        return "没有附加调试器,系统会阻断可执行内存。 ePhone使用解释器核心,不需要JIT."
    }
}

/// Reads the probe implemented in QEMUBridge.m.
enum JITDetector {
    static func current() -> JITStatus {
        let raw = ephone_check_jit()
        let summaryPointer = ephone_jit_summary()
        let summary = String(cString: summaryPointer)

        // JIT needs a JIT core in the app, plus either a debugger or a
        // prepared JIT region for this app session. The memory test alone is
        // not JIT. Repeat the debugger check here so an older core cannot
        // show JIT ON.
        let debugged = raw.cs_debugged != 0
        let executable = raw.executable_memory != 0
        let jitRegionReady = raw.jit_region_ready != 0
        let hasJITCore = raw.jit_core_bundled != 0
        return JITStatus(
            isActive: raw.jit_active != 0 && (debugged || jitRegionReady),
            isDebugged: debugged,
            hasExecutableMemory: executable,
            hasJITCore: hasJITCore,
            hasJitRegion: jitRegionReady && hasJITCore,
            secureKernelEnabled: raw.secure_kernel != 0,
            summary: summary,
            signing: SigningInfo.current()
        )
    }
}
