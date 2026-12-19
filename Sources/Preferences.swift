import Foundation

struct PreferenceError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum Setting: String, Sendable {
    case on, off, absent

    init(_ value: Any?, key: String) throws {
        guard let value else {
            self = .absent
            return
        }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw PreferenceError("\(key) 应为布尔值，实际读到 \(value)。")
        }
        self = number.boolValue ? .on : .off
    }
}

typealias Settings = [String: Setting]

let softwareUpdateDomain = "com.apple.SoftwareUpdate"
let systemBackupDomain = "local.xianyu.UpdateSwitch"

let blockedSettings: Settings = [
    "DisableSoftwareUpdateBadging": .on,
    "DisableSoftwareUpdateNotifications": .on,
    "AutomaticDownload": .off,
    "AutomaticallyInstallMacOSUpdates": .off
]

func readPreferences(_ domainPath: String) throws -> [String: Any] {
    let fileURL = URL(fileURLWithPath: domainPath + ".plist")
    let rawData: Data
    do {
        rawData = try Data(contentsOf: fileURL)
    } catch CocoaError.fileReadNoSuchFile {
        return [:]
    }
    let decoded = try PropertyListSerialization.propertyList(from: rawData, format: nil)
    guard let dictionary = decoded as? [String: Any] else {
        throw PreferenceError("偏好文件格式错误，\(fileURL.path) 的根节点不是字典。")
    }
    return dictionary
}

struct UpdatePreferences: Equatable, Sendable {
    let directory: String
    let current: Settings
    let original: Settings?

    var isBlocked: Bool { current == blockedSettings }
    var hasBackup: Bool { original != nil }

    init(directory: String = "/Library/Preferences", current: Settings, original: Settings?) {
        self.directory = directory
        self.current = current
        self.original = original
    }

    init(directory: String = "/Library/Preferences") throws {
        self.directory = directory
        let systemValues = try readPreferences("\(directory)/\(softwareUpdateDomain)")
        var parsedCurrent = Settings()
        for key in blockedSettings.keys {
            parsedCurrent[key] = try Setting(systemValues[key], key: key)
        }
        current = parsedCurrent

        let backupValues = try readPreferences("\(directory)/\(systemBackupDomain)")
        guard let rawSnapshot = backupValues["Original"] else {
            original = nil
            return
        }
        guard let savedSnapshot = rawSnapshot as? [String: String],
              savedSnapshot.keys.sorted() == blockedSettings.keys.sorted() else {
            throw PreferenceError("原设置备份不完整，已停止修改。备份内容为 \(rawSnapshot)。")
        }
        original = try savedSnapshot.mapValues { rawValue in
            guard let setting = Setting(rawValue: rawValue) else {
                throw PreferenceError("系统备份中存在无法识别的值 \(rawValue)。")
            }
            return setting
        }
    }

    func needsAuthorization(restoring: Bool) -> Bool {
        restoring ? hasBackup : (!isBlocked || !hasBackup)
    }

    func expectedStateAfterChange(restoring: Bool) -> (current: Settings, original: Settings?) {
        if restoring {
            return (original ?? current, nil)
        }
        return (blockedSettings, original ?? current)
    }

    func commands(restoring: Bool) throws -> String {
        let systemTarget = shellQuote("\(directory)/\(softwareUpdateDomain)")
        let backupTarget = shellQuote("\(directory)/\(systemBackupDomain)")
        var lines = ["set -e"]

        let desiredSettings: Settings
        if restoring {
            desiredSettings = original ?? current
        } else {
            desiredSettings = blockedSettings
            if original == nil {
                let snapshotPairs = current.sorted { $0.key < $1.key }.map { "\($0.key) -string \($0.value.rawValue)" }
                lines.append("/usr/bin/defaults write \(backupTarget) Original -dict " + snapshotPairs.joined(separator: " "))
                lines.append("/usr/bin/defaults read \(backupTarget) Original >/dev/null")
            }
        }

        for (key, targetValue) in desiredSettings.sorted(by: { $0.key < $1.key }) where current[key] != targetValue {
            if targetValue == .absent {
                lines.append("/usr/bin/defaults delete \(systemTarget) \(key)")
            } else {
                let boolLiteral = targetValue == .on ? "true" : "false"
                let readExpected = targetValue == .on ? 1 : 0
                lines.append("/usr/bin/defaults write \(systemTarget) \(key) -bool \(boolLiteral)")
                lines.append("test \"$(/usr/bin/defaults read \(systemTarget) \(key))\" = \(readExpected) || { echo '未能写入 \(key)' >&2; exit 1; }")
            }
        }

        if restoring && original != nil {
            lines.append("/usr/bin/defaults delete \(backupTarget) Original")
        }
        return lines.joined(separator: "\n")
    }
}

func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func authorizationScript(_ commands: String) throws -> NSAppleScript {
    let escaped = commands
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
    guard let script = NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges") else {
        throw PreferenceError("无法创建 macOS 管理员授权请求。")
    }
    return script
}

func executePrivilegedCommands(_ commands: String) throws {
    let script = try authorizationScript(commands)
    var failure: NSDictionary?
    script.executeAndReturnError(&failure)
    guard let failure else { return }
    if failure[NSAppleScript.errorNumber] as? Int == -128 {
        throw CancellationError()
    }
    throw PreferenceError(failure[NSAppleScript.errorMessage] as? String ?? failure.description)
}
