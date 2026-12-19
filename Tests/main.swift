import Foundation

let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Update Switch '\(UUID())")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: directory) }

let system = directory.appendingPathComponent("\(softwareUpdateDomain).plist")
let backup = directory.appendingPathComponent("\(systemBackupDomain).plist")
let hosts = directory.appendingPathComponent("hosts")
let baseHosts = "127.0.0.1 localhost\n::1 localhost\n"

let originals: [[String: Bool]] = [
    ["AutomaticDownload": false, "AutomaticallyInstallMacOSUpdates": false, "SplatEnabled": true],
    ["AutomaticDownload": true, "DisableSoftwareUpdateBadging": false, "DisableSoftwareUpdateNotifications": true, "ConfigDataInstall": false],
    ["CriticalUpdateInstall": true]
]

func execute(_ prefs: UpdatePreferences, restoring: Bool) throws -> UpdatePreferences {
    let commands = try prefs.commands(restoring: restoring)
    for forbidden in ["scutil", "hosts", "Shadowrocket", "sqlite", "Proxy", "networksetup"] {
        precondition(!commands.contains(forbidden), "不应修改网络配置：\(forbidden)")
    }
    let script = try authorizationScript(commands)
    var error: NSDictionary?
    guard script.compileAndReturnError(&error) else {
        throw PreferenceError("脚本编译失败：\(String(describing: error))")
    }
    let privilegeSuffix = " with administrator privileges"
    guard let source = script.source,
          source.hasSuffix(privilegeSuffix),
          let isolated = NSAppleScript(source: String(source.dropLast(privilegeSuffix.count))) else {
        throw PreferenceError("无法生成隔离测试脚本")
    }
    isolated.executeAndReturnError(&error)
    if let error {
        throw PreferenceError(error.description)
    }
    return try UpdatePreferences(directory: directory.path)
}

// MARK: - 1. 系统级偏好全链路集成测试

for values in originals {
    try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: system)
    try baseHosts.write(to: hosts, atomically: true, encoding: .utf8)

    let start = try UpdatePreferences(directory: directory.path)
    precondition(start.needsAuthorization(restoring: false))
    precondition(!start.needsAuthorization(restoring: true))

    let blocked = try execute(start, restoring: false)
    let expectedBlocked = start.expectedStateAfterChange(restoring: false)
    precondition(blocked.current == expectedBlocked.current && blocked.original == expectedBlocked.original)
    precondition(blocked.isBlocked && blocked.hasBackup)
    precondition(!blocked.needsAuthorization(restoring: false))
    precondition(blocked.needsAuthorization(restoring: true))

    let unchangedHosts = try String(contentsOf: hosts, encoding: .utf8)
    precondition(unchangedHosts == baseHosts)

    let repeated = try execute(blocked, restoring: false)
    precondition(blocked == repeated)

    var tampered = try readPreferences(system.deletingPathExtension().path)
    tampered["DisableSoftwareUpdateBadging"] = false
    try PropertyListSerialization.data(fromPropertyList: tampered, format: .binary, options: 0).write(to: system)
    let partial = try UpdatePreferences(directory: directory.path)
    precondition(!partial.isBlocked && partial.needsAuthorization(restoring: false))

    let repaired = try execute(partial, restoring: false)
    precondition(repaired == blocked)

    let externalHostsEdit = baseHosts + "\n127.0.0.1 keep.example\n"
    try externalHostsEdit.write(to: hosts, atomically: true, encoding: .utf8)

    let beforeRestore = try UpdatePreferences(directory: directory.path)
    let restored = try execute(beforeRestore, restoring: true)
    let expectedRestored = beforeRestore.expectedStateAfterChange(restoring: true)
    precondition(restored.current == expectedRestored.current && restored.original == expectedRestored.original)
    precondition(restored.current == start.current && !restored.hasBackup)

    let remainingHosts = try String(contentsOf: hosts, encoding: .utf8)
    precondition(remainingHosts == externalHostsEdit)

    let endValues = try readPreferences(system.deletingPathExtension().path)
    precondition(endValues as? [String: Bool] == values)
}

// 损坏备份拦截测试
try PropertyListSerialization.data(fromPropertyList: ["Original": ["bad": "bad"]], format: .xml, options: 0).write(to: backup)
do {
    _ = try UpdatePreferences(directory: directory.path)
    fatalError("接受了损坏的备份")
} catch is PreferenceError {
    print("已拒绝不完整的系统备份")
}

// MARK: - 2. 账户级纯逻辑单元测试（不触碰真实系统账户配置）

let disabledLaunchctlOutput = """
disabled services = {
\t"com.apple.SoftwareUpdateNotificationManager.other" => enabled
\t"com.apple.SoftwareUpdateNotificationManager" => disabled
}
"""
let legacyTrueLaunchctlOutput = """
disabled services = {
\t"com.apple.SoftwareUpdateNotificationManager" => true
}
"""
let enabledLaunchctlOutput = """
disabled services = {
\t"com.apple.SoftwareUpdateNotificationManager" => enabled
}
"""
precondition(isLaunchAgentDisabled(disabledLaunchctlOutput))
precondition(isLaunchAgentDisabled(legacyTrueLaunchctlOutput))
precondition(!isLaunchAgentDisabled(enabledLaunchctlOutput))
precondition(!isLaunchAgentDisabled("disabled services = {\n}"))

// 原本不存在 DisabledSystemSettings 键：禁用后新增，恢复后返回 nil 删除该键
let addedFromNil = resolvedDisabledPanes(current: nil, disableUpdatePane: true, originalWasEmptyList: false)
precondition(addedFromNil == [softwareUpdatePaneIdentifier])
let restoredToNil = resolvedDisabledPanes(current: addedFromNil, disableUpdatePane: false, originalWasEmptyList: false)
precondition(restoredToNil == nil)

// 原本存在空数组 []：恢复后保留空数组而非删除键
let addedFromEmpty = resolvedDisabledPanes(current: [], disableUpdatePane: true, originalWasEmptyList: true)
precondition(addedFromEmpty == [softwareUpdatePaneIdentifier])
let restoredToEmpty = resolvedDisabledPanes(current: addedFromEmpty, disableUpdatePane: false, originalWasEmptyList: true)
precondition(restoredToEmpty == [])

// 原本已有其他被禁用面板：禁用和恢复均不得误伤原列表，且重复禁用不产生重复项
let existingOther = ["com.apple.Appearance-Settings.extension"]
let merged = resolvedDisabledPanes(current: existingOther, disableUpdatePane: true, originalWasEmptyList: false)
precondition(merged == ["com.apple.Appearance-Settings.extension", softwareUpdatePaneIdentifier])
let mergedTwice = resolvedDisabledPanes(current: merged, disableUpdatePane: true, originalWasEmptyList: false)
precondition(mergedTwice == merged)
let restoredKeepOther = resolvedDisabledPanes(current: mergedTwice, disableUpdatePane: false, originalWasEmptyList: false)
precondition(restoredKeepOther == existingOther)

print("通过全部系统级偏好测试（3 组全链路 + 损坏备份拦截）与账户级纯逻辑测试")
