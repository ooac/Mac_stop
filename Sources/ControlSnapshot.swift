import Foundation

struct ControlSnapshot: Equatable, Sendable {
    let preferences: UpdatePreferences
    let account: AccountSettings

    var hasBackup: Bool { preferences.hasBackup || account.hasBackup }
    var restrictionsSet: Bool { preferences.isBlocked && account.blocked }
    var servicePending: Bool { preferences.service.disabled == preferences.service.loaded }

    var systemDisabledCount: Int {
        systemItems.filter(\.isDisabled).count
    }

    var accountDisabledCount: Int {
        (account.paneDisabled ? 1 : 0) + (account.notificationDisabled ? 1 : 0)
    }

    // 恢复后自动下载和安装可能仍然关闭。没有快照时，这些是用户自己的偏好。
    var switchState: UpdateSwitchState {
        if restrictionsSet { return .updatesOff }
        return hasBackup ? .partial : .updatesOn
    }

    var unrestrictedTitle: String {
        if account.paneDisabled || preferences.service.disabled { return "沿用系统设置" }
        if !preferences.service.loaded { return "更新服务尚未加载" }
        return "手动更新已开启"
    }

    var unrestrictedSubtitle: String {
        if account.paneDisabled { return "软件更新入口已由其他设置禁用" }
        if preferences.service.disabled { return "系统更新服务原本已设置停用" }
        if !preferences.service.loaded { return "已允许启动，请重启 Mac 后复查" }
        if preferences.current["AutomaticDownload"] == .off &&
            preferences.current["AutomaticallyInstallMacOSUpdates"] == .off {
            return "自动下载与自动安装仍保持关闭"
        }
        return "自动下载与安装沿用系统设置"
    }

    var restrictedTitle: String {
        preferences.service.loaded ? "更新服务尚未停用" : "系统更新服务已停用"
    }

    var restrictedSubtitle: String {
        if !hasBackup { return "非本工具创建，暂无原始备份" }
        if preferences.service.loaded { return "请重启 Mac 后复查，终端仍可能更新" }
        return "已限制直连，代理仍可能下载更新包"
    }

    var systemItems: [ProtectionItem] {
        let system = preferences.current
        return [
            ProtectionItem(
                id: updateServiceLabel,
                icon: "service",
                title: "系统更新服务",
                statusText: preferences.service.status,
                isDisabled: preferences.service.disabled && !preferences.service.loaded,
                detailHint: "launchctl system/\(updateServiceLabel) · 停用设置与服务加载状态分别检查"
            ),
            ProtectionItem(
                id: "UpdateHosts",
                icon: "network",
                title: "更新域名直连",
                statusText: preferences.hosts.blocked ? "已限制" : (preferences.hosts.installed.isEmpty ? "未限制" : "部分限制"),
                isDisabled: preferences.hosts.blocked,
                detailHint: "仅限本机解析，代理可绕过。\(UpdateHosts.domains.joined(separator: "、"))"
            ),
            ProtectionItem(
                id: "AutomaticDownload",
                icon: "download",
                title: "自动下载",
                statusText: booleanText(system["AutomaticDownload"]),
                isDisabled: system["AutomaticDownload"] == .off,
                detailHint: "/Library/Preferences/\(softwareUpdateDomain).plist · AutomaticDownload"
            ),
            ProtectionItem(
                id: "AutomaticallyInstallMacOSUpdates",
                icon: "install",
                title: "自动安装 macOS",
                statusText: booleanText(system["AutomaticallyInstallMacOSUpdates"]),
                isDisabled: system["AutomaticallyInstallMacOSUpdates"] == .off,
                detailHint: "/Library/Preferences/\(softwareUpdateDomain).plist · AutomaticallyInstallMacOSUpdates"
            ),
            ProtectionItem(
                id: "DisableSoftwareUpdateBadging",
                icon: "badge",
                title: "更新红点偏好",
                statusText: toggledText(system["DisableSoftwareUpdateBadging"], onLabel: "设为隐藏", offLabel: "允许显示"),
                isDisabled: system["DisableSoftwareUpdateBadging"] == .on,
                detailHint: "/Library/Preferences/\(softwareUpdateDomain).plist · DisableSoftwareUpdateBadging"
            ),
            ProtectionItem(
                id: "DisableSoftwareUpdateNotifications",
                icon: "bell",
                title: "更新通知偏好",
                statusText: toggledText(system["DisableSoftwareUpdateNotifications"], onLabel: "已静默", offLabel: "允许通知"),
                isDisabled: system["DisableSoftwareUpdateNotifications"] == .on,
                detailHint: "/Library/Preferences/\(softwareUpdateDomain).plist · DisableSoftwareUpdateNotifications"
            )
        ]
    }

    var accountItems: [ProtectionItem] {
        [
            ProtectionItem(
                id: "DisabledSystemSettings",
                icon: "settings-lock",
                title: "软件更新入口",
                statusText: account.paneDisabled ? "已禁用" : "可用",
                isDisabled: account.paneDisabled,
                detailHint: "com.apple.systempreferences · DisabledSystemSettings (\(softwareUpdatePaneIdentifier))"
            ),
            ProtectionItem(
                id: "SoftwareUpdateNotificationManager",
                icon: "process",
                title: "更新通知启动项",
                statusText: account.notificationDisabled ? "已停用" : "系统默认",
                isDisabled: account.notificationDisabled,
                detailHint: "launchctl gui/<uid>/\(notificationAgentLabel)"
            )
        ]
    }

    private func booleanText(_ value: Setting?) -> String {
        switch value {
        case .on: return "已开启"
        case .off: return "已关闭"
        default: return "系统默认"
        }
    }

    private func toggledText(_ value: Setting?, onLabel: String, offLabel: String) -> String {
        switch value {
        case .on: return onLabel
        case .off: return offLabel
        default: return "系统默认"
        }
    }
}

struct ProtectionItem: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let statusText: String
    let isDisabled: Bool
    let detailHint: String
}

enum UpdateSwitchState: Equatable {
    case updatesOff
    case updatesOn
    case partial
    case unavailable
}
