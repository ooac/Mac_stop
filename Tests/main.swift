import Foundation

let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Update Switch '\(UUID())")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)


let system = directory.appendingPathComponent("\(softwareUpdateDomain).plist")
let backup = directory.appendingPathComponent("\(systemBackupDomain).plist")
let hosts = directory.appendingPathComponent("hosts")
let baseHosts = "127.0.0.1 localhost\n::1 localhost\n"
let launchctl = directory.appendingPathComponent("launchctl")
let disabledFlag = directory.appendingPathComponent("disabled")
let loadedFlag = directory.appendingPathComponent("loaded")
let simulatedLaunchctl = """
#!/bin/sh
set -eu
cd \(shellQuote(directory.path))
case "$*" in
    'disable system/com.apple.softwareupdated') touch disabled ;;
    'enable system/com.apple.softwareupdated') rm disabled ;;
    'print-disabled system')
        state=enabled
        if test -f disabled; then state=disabled; fi
        printf '"com.apple.softwareupdated" => %s\\n' "$state" ;;
    'print system/com.apple.softwareupdated') test -f loaded || exit 113 ;;
    'bootstrap system /System/Library/LaunchDaemons/com.apple.softwareupdated.plist')
        if test -f protected; then exit 150; fi
        touch loaded ;;
    *) echo "unexpected launchctl arguments $*" >&2; exit 1 ;;
esac
"""
try simulatedLaunchctl.write(to: launchctl, atomically: true, encoding: .utf8)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launchctl.path)
try "".write(to: loadedFlag, atomically: true, encoding: .utf8)

func readTestPreferences() throws -> UpdatePreferences {
    try UpdatePreferences(
        directory: directory.path,
        service: UpdateService(disabled: FileManager.default.fileExists(atPath: disabledFlag.path),
                               loaded: FileManager.default.fileExists(atPath: loadedFlag.path)),
        hosts: UpdateHosts(path: hosts.path)
    )
}

let originals: [[String: Bool]] = [
    ["AutomaticDownload": false, "AutomaticallyInstallMacOSUpdates": false, "SplatEnabled": true],
    ["AutomaticDownload": true, "DisableSoftwareUpdateBadging": false, "DisableSoftwareUpdateNotifications": true, "ConfigDataInstall": false],
    ["CriticalUpdateInstall": true]
]

func execute(_ prefs: UpdatePreferences, restoring: Bool) throws -> UpdatePreferences {
    precondition(prefs.directory == directory.path && prefs.hosts.path == hosts.path)
    let commands = try prefs.commands(restoring: restoring)
        .replacingOccurrences(of: "/bin/launchctl", with: shellQuote(launchctl.path))
    for forbidden in ["scutil", "/etc/hosts", "Shadowrocket", "sqlite", "Proxy", "networksetup",
                      "/bin/launchctl", "bootout", "crontab", "com.apple.mobile.softwareupdated"] {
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
    let result = try readTestPreferences()
    try prefs.verifyChange(result, restoring: restoring)
    return result
}

// MARK: - 1. 系统级偏好全链路集成测试

let unrestrictedAccount = AccountSettings(panes: nil, notificationDisabled: false, original: nil)
let limitedAccount = AccountSettings(
    panes: [softwareUpdatePaneIdentifier], notificationDisabled: true,
    original: ["pane": false, "emptyList": false, "notification": false]
)

for values in originals {
    try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: system)
    try baseHosts.write(to: hosts, atomically: true, encoding: .utf8)

    let start = try readTestPreferences()
    precondition(start.needsAuthorization(restoring: false))
    precondition(!start.needsAuthorization(restoring: true))

    let blocked = try execute(start, restoring: false)
    let expectedBlocked = start.expectedStateAfterChange(restoring: false)
    precondition(blocked.current == expectedBlocked.current && blocked.original == expectedBlocked.original)
    precondition(blocked.isBlocked && blocked.hasBackup)
    precondition(ControlSnapshot(preferences: blocked, account: limitedAccount).switchState == .updatesOff)
    precondition(ControlSnapshot(preferences: blocked, account: unrestrictedAccount).switchState == .partial)
    precondition(!blocked.needsAuthorization(restoring: false))
    precondition(blocked.needsAuthorization(restoring: true))

    let blockedHosts = try String(contentsOf: hosts, encoding: .utf8)
    precondition(blockedHosts == baseHosts + UpdateHosts.entries.joined(separator: "\n") + "\n")
    let waiting = ControlSnapshot(preferences: blocked, account: limitedAccount)
    precondition(waiting.servicePending && waiting.restrictedTitle == "更新服务尚未停用")
    precondition(waiting.systemDisabledCount == 5)

    let repeated = try execute(blocked, restoring: false)
    precondition(blocked == repeated)

    var tampered = try readPreferences(system.deletingPathExtension().path)
    tampered["DisableSoftwareUpdateBadging"] = false
    try PropertyListSerialization.data(fromPropertyList: tampered, format: .binary, options: 0).write(to: system)
    try blockedHosts.replacingOccurrences(of: UpdateHosts.entries[0] + "\n", with: "")
        .write(to: hosts, atomically: true, encoding: .utf8)
    let partial = try readTestPreferences()
    precondition(!partial.isBlocked && partial.needsAuthorization(restoring: false))
    precondition(ControlSnapshot(preferences: partial, account: limitedAccount).switchState == .partial)

    let repaired = try execute(partial, restoring: false)
    precondition(repaired == blocked)

    let externalHostsEdit = "\n127.0.0.1 keep.example\n0.0.0.0 mesu.apple.com # my rule\n"
    let repairedHosts = try String(contentsOf: hosts, encoding: .utf8)
    try (repairedHosts + externalHostsEdit).write(to: hosts, atomically: true, encoding: .utf8)

    try FileManager.default.removeItem(at: loadedFlag)
    let beforeRestore = try readTestPreferences()
    let afterReboot = ControlSnapshot(preferences: beforeRestore, account: limitedAccount)
    precondition(!afterReboot.servicePending && afterReboot.systemDisabledCount == 6)
    precondition(afterReboot.restrictedTitle == "系统更新服务已停用")
    let restored = try execute(beforeRestore, restoring: true)
    let expectedRestored = beforeRestore.expectedStateAfterChange(restoring: true)
    precondition(restored.current == expectedRestored.current && restored.original == expectedRestored.original)
    precondition(restored.current == start.current && !restored.hasBackup)
    precondition(ControlSnapshot(preferences: restored, account: limitedAccount).switchState == .partial)
    let reopened = ControlSnapshot(preferences: restored, account: unrestrictedAccount)
    precondition(reopened.switchState == .updatesOn)
    precondition(reopened.unrestrictedTitle == "手动更新已开启")
    if values["AutomaticDownload"] == false && values["AutomaticallyInstallMacOSUpdates"] == false {
        precondition(reopened.systemDisabledCount == 2 && reopened.accountDisabledCount == 0)
        precondition(reopened.unrestrictedSubtitle == "自动下载与自动安装仍保持关闭")
        print("已通过手动更新恢复测试，系统设置 2/6、当前账户 0/2、无快照")
    }

    let remainingHosts = try String(contentsOf: hosts, encoding: .utf8)
    precondition(remainingHosts == baseHosts + externalHostsEdit)
    precondition(restored.service == start.service)

    let endValues = try readPreferences(system.deletingPathExtension().path)
    precondition(endValues as? [String: Bool] == values)
}

// 已停用的服务不应在恢复时被打开。
try "".write(to: disabledFlag, atomically: true, encoding: .utf8)
try FileManager.default.removeItem(at: loadedFlag)
let alreadyDisabled = try readTestPreferences()
let disabledAgain = try execute(alreadyDisabled, restoring: false)
let originalDisabled = try execute(disabledAgain, restoring: true)
precondition(originalDisabled == alreadyDisabled)
try FileManager.default.removeItem(at: disabledFlag)

// SIP 拒绝立即加载时，恢复设置但不误报手动检查可用。
let protectedFlag = directory.appendingPathComponent("protected")
try "".write(to: protectedFlag, atomically: true, encoding: .utf8)
let pending = try execute(readTestPreferences(), restoring: false)
let afterEnable = try execute(pending, restoring: true)
let needsRestart = ControlSnapshot(preferences: afterEnable, account: unrestrictedAccount)
precondition(needsRestart.servicePending && needsRestart.unrestrictedTitle == "更新服务尚未加载")
try FileManager.default.removeItem(at: protectedFlag)

// 6.3 备份没有服务项。
let legacy = blockedSettings.mapValues { _ in "absent" }
try PropertyListSerialization.data(fromPropertyList: ["Original": legacy], format: .binary, options: 0).write(to: backup)
let legacySettings = try readTestPreferences()
let restoreLegacy = try legacySettings.commands(restoring: true)
precondition(!restoreLegacy.contains("launchctl") && !restoreLegacy.contains("hosts"))
let restoredLegacy = try execute(legacySettings, restoring: true)
precondition(!restoredLegacy.hasBackup && restoredLegacy.current.values.allSatisfy { $0 == .absent })
print("通过服务停用、重启、SIP 拒绝加载、原先已停用、直连规则修复及旧版恢复测试")

// 损坏备份拦截测试
try PropertyListSerialization.data(fromPropertyList: ["Original": ["bad": "bad"]], format: .xml, options: 0).write(to: backup)
do {
    _ = try readTestPreferences()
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

try FileManager.default.removeItem(at: directory)
