//
//  SigningInfo.swift
//  ePhone
//
//  Reads the installed app's provisioning profile. StikDebug can only attach to
//  an app that carries the get-task-allow entitlement, and that entitlement comes
//  from the certificate used to sign the app.
//

import Foundation

/// What the installed app's signature allows.
struct SigningInfo: Equatable {
    enum EntitlementState: String, Equatable {
        case present
        case missing
        case unknown

        var label: String {
            switch self {
            case .present: return "Present"
            case .missing: return "缺失"
            case .unknown: return "Unknown"
            }
        }
    }

    let hasProvisioningProfile: Bool
    let getTaskAllow: EntitlementState
    let profileName: String?
    let teamIdentifier: String?
    let expirationDate: Date?
    let isExpired: Bool

    /// True when a development profile with get-task-allow is installed.
    var isDevelopmentSigned: Bool {
        getTaskAllow == .present && !isExpired
    }

    /// True when the signature blocks debugger attach.
    var needsResignForJIT: Bool {
        getTaskAllow == .missing || (hasProvisioningProfile && isExpired)
    }

    var entitlementDetail: String {
        switch getTaskAllow {
        case .present:
            if isExpired {
                return "描述文件已过期。 Reinstall ePhone获得新的开发概况."
            }
            return "该应用签名开发. StikDebug可以附加并打开JIT."
        case .missing:
            return "此签名不允许调试器。 使用开发证书使用 AltStore, SideStore 或 Sideloadly 安装 ePhone。 分发证书中绝不包括任务记录。"
        case .unknown:
            return "ePhone 找不到可读的供给配置。 使用开发证书使用 AltStore、 SideStore 或 Sideloadly 安装该应用程序, 然后再次点击检查。"
        }
    }

    var profileSummary: String {
        guard hasProvisioningProfile else {
            return "无嵌入式描述文件"
        }
        var parts: [String] = []
        if let name = profileName, !name.isEmpty {
            parts.append(name)
        }
        if let team = teamIdentifier, !team.isEmpty {
            parts.append("\(team)团队")
        }
        if let date = expirationDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            parts.append(isExpired
                         ? "过期的\(formatter.string(from: date))"
                         : "过期的\(formatter.string(from: date))")
        }
        return parts.isEmpty ? "简介" : parts.joined(separator: " · ")
    }

    /// Reads `embedded.mobileprovision` from the app bundle.
    static func current() -> SigningInfo {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let root = profilePlist(from: data) else {
            return SigningInfo(hasProvisioningProfile: false,
                               getTaskAllow: .unknown,
                               profileName: nil,
                               teamIdentifier: nil,
                               expirationDate: nil,
                               isExpired: false)
        }

        let entitlements = root["Entitlements"] as? [String: Any]
        // The profile is readable. If Entitlements or get-task-allow is absent,
        // the entitlement is missing, not unknown.
        var state: EntitlementState = .missing
        if let allow = entitlements?["get-task-allow"] as? Bool {
            state = allow ? .present : .missing
        }

        let expiry = root["ExpirationDate"] as? Date
        let team = (root["TeamIdentifier"] as? [String])?.first

        return SigningInfo(hasProvisioningProfile: true,
                           getTaskAllow: state,
                           profileName: root["Name"] as? String,
                           teamIdentifier: team,
                           expirationDate: expiry,
                           isExpired: expiry.map { $0 < Date() } ?? false)
    }

    /// A provisioning profile is a CMS envelope around an XML plist.
    private static func profilePlist(from data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8),
                                   in: start.lowerBound..<data.endIndex) else {
            return nil
        }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml,
                                                                       options: [],
                                                                       format: nil) else {
            return nil
        }
        return plist as? [String: Any]
    }
}
