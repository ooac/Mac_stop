import Foundation

private let systemPreferencesDomain = "com.apple.systempreferences"
private let disabledSettingsKey = "DisabledSystemSettings"
let softwareUpdatePaneIdentifier = "com.apple.Software-Update-Settings.extension"
let notificationAgentLabel = "com.apple.SoftwareUpdateNotificationManager"
private let userBackupDomain = "local.xianyu.UpdateSwitch.account"
private let userBackupKey = "Original"
private let requiredBackupKeys = ["emptyList", "notification", "pane"]

private var guiSessionDomain: String { "gui/\(getuid())" }

func runLaunchctl(_ arguments: String..., missingServiceIsEmpty: Bool = false) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let outputData = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(decoding: outputData, as: UTF8.self)
    if missingServiceIsEmpty && process.terminationStatus == 113 { return "" }
    guard process.terminationStatus == 0 else {
        throw PreferenceError("launchctl \(arguments) 返回 \(process.terminationStatus)，输出：\(output)")
    }
    return output
}

private func readUserPreference(_ domain: String, _ key: String) -> Any? {
    CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
}

private func writeUserPreference(_ domain: String, _ key: String, _ value: Any?) throws {
    CFPreferencesSetValue(key as CFString, value as CFPropertyList?, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    guard CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
        throw PreferenceError("无法保存 \(domain) 的 \(key)。")
    }
}

func isLaunchAgentDisabled(_ printDisabledOutput: String, label: String = notificationAgentLabel) -> Bool {
    let quotedLabel = "\"\(label)\""
    for rawLine in printDisabledOutput.split(whereSeparator: \.isNewline) {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix(quotedLabel) else { continue }
        let remainder = line.dropFirst(quotedLabel.count).trimmingCharacters(in: .whitespaces)
        guard remainder.hasPrefix("=>") else { continue }
        let stateToken = remainder.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return stateToken == "disabled" || stateToken == "true"
    }
    return false
}

func resolvedDisabledPanes(current: [String]?, disableUpdatePane: Bool, originalWasEmptyList: Bool) -> [String]? {
    var updated = (current ?? []).filter { $0 != softwareUpdatePaneIdentifier }
    if disableUpdatePane {
        updated.append(softwareUpdatePaneIdentifier)
    }
    if updated.isEmpty && !originalWasEmptyList {
        return nil
    }
    return updated
}

struct AccountSettings: Equatable, Sendable {
    let panes: [String]?
    let notificationDisabled: Bool
    let original: [String: Bool]?

    var paneDisabled: Bool { panes?.contains(softwareUpdatePaneIdentifier) == true }
    var blocked: Bool { paneDisabled && notificationDisabled }
    var hasBackup: Bool { original != nil }

    init(panes: [String]?, notificationDisabled: Bool, original: [String: Bool]?) {
        self.panes = panes
        self.notificationDisabled = notificationDisabled
        self.original = original
    }

    init() throws {
        let rawPanes = readUserPreference(systemPreferencesDomain, disabledSettingsKey)
        if let rawPanes, !(rawPanes is [String]) {
            throw PreferenceError("\(disabledSettingsKey) 应为字符串数组，实际读到 \(rawPanes)。")
        }
        panes = rawPanes as? [String]

        let overrides = try runLaunchctl("print-disabled", guiSessionDomain)
        notificationDisabled = isLaunchAgentDisabled(overrides)

        let rawBackup = readUserPreference(userBackupDomain, userBackupKey)
        original = rawBackup as? [String: Bool]
        if let rawBackup, original?.keys.sorted() != requiredBackupKeys {
            throw PreferenceError("账户备份格式无效，实际读到 \(rawBackup)。")
        }
    }

    func apply(restoring: Bool) throws {
        if restoring && original == nil { return }

        let snapshot = original ?? [
            "pane": paneDisabled,
            "notification": notificationDisabled,
            "emptyList": panes == []
        ]
        if original == nil {
            try writeUserPreference(userBackupDomain, userBackupKey, snapshot)
        }

        let targetPaneDisabled = !restoring || snapshot["pane"] == true
        let targetNotificationDisabled = !restoring || snapshot["notification"] == true

        if paneDisabled != targetPaneDisabled {
            let nextPanes = resolvedDisabledPanes(
                current: panes,
                disableUpdatePane: targetPaneDisabled,
                originalWasEmptyList: snapshot["emptyList"] == true
            )
            try writeUserPreference(systemPreferencesDomain, disabledSettingsKey, nextPanes)
        }

        if notificationDisabled != targetNotificationDisabled {
            let action = targetNotificationDisabled ? "disable" : "enable"
            _ = try runLaunchctl(action, "\(guiSessionDomain)/\(notificationAgentLabel)")
        }

        let verified = try AccountSettings()
        guard verified.paneDisabled == targetPaneDisabled,
              verified.notificationDisabled == targetNotificationDisabled else {
            throw PreferenceError(
                "账户设置复查未通过。入口禁用值为 \(verified.paneDisabled)，通知启动项禁用值为 \(verified.notificationDisabled)。"
            )
        }

        if restoring {
            try writeUserPreference(userBackupDomain, userBackupKey, nil)
        }
    }
}
