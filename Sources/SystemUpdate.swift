import Foundation

let updateServiceLabel = "com.apple.softwareupdated"

struct UpdateService: Equatable, Sendable {
    let disabled: Bool
    let state: String?

    var loaded: Bool { state != nil }

    static func read(domain: String, label: String) throws -> UpdateService {
        let overrides = try runLaunchctl("print-disabled", domain)
        let registration = try runLaunchctl("print", "\(domain)/\(label)", missingServiceIsEmpty: true)
        return UpdateService(disabled: isLaunchAgentDisabled(overrides, label: label),
                             state: try serviceState(registration, label: label))
    }

    static func serviceState(_ registration: String, label: String) throws -> String? {
        if registration.isEmpty { return nil }
        // 只读取服务本身的 state，忽略下层任务的 state 和 job state。
        for line in registration.split(whereSeparator: \.isNewline) {
            let field = line.trimmingCharacters(in: .whitespaces)
            if field.hasPrefix("state = ") { return String(field.dropFirst("state = ".count)) }
        }
        throw PreferenceError("无法识别 \(label) 的运行状态，读到 \(registration.prefix(80))。")
    }

    var status: String {
        if state == "running" { return "运行中" }
        if loaded { return "已加载" }
        return disabled ? "已停用" : "未加载"
    }

    // 仅恢复 6.4 留下的启动设置，新限制不写入 launchd。
    func restoreCommands(originallyDisabled: Bool) -> [String] {
        let target = "system/\(updateServiceLabel)"
        var lines: [String] = []
        if disabled != originallyDisabled {
            lines.append("/bin/launchctl \(originallyDisabled ? "disable" : "enable") \(target)")
            let expected = originallyDisabled ? "disabled" : "enabled"
            lines.append("""
            overrides=$(/bin/launchctl print-disabled system)
            state=$(/usr/bin/printf '%s\\n' "$overrides" | /usr/bin/awk '$1 == "\\"\(updateServiceLabel)\\"" { print $3 }')
            test "$state" = \(expected) || { echo "系统更新服务设置复查失败，读到 $state" >&2; exit 1; }
            """)
        }
        // SIP 不允许立即卸载正在运行的系统服务。恢复时仅在尚未加载时请求重新注册。
        if !originallyDisabled && !loaded {
            lines.append("""
            /bin/launchctl print \(target) >/dev/null 2>&1 || {
              rc=$?
              if [ "$rc" != 113 ]; then echo "无法读取更新服务，错误码 $rc" >&2; exit "$rc"; fi
              /bin/launchctl bootstrap system /System/Library/LaunchDaemons/\(updateServiceLabel).plist || {
                rc=$?
                if [ "$rc" != 150 ]; then
                  /bin/launchctl print \(target) >/dev/null || exit "$rc"
                fi
              }
            }
            """)
        }
        return lines
    }
}

// 只匹配系统更新目录和下载主机。保留激活、恢复、App Store 和通用 CDN。
struct UpdateHosts: Equatable, Sendable {
    static let domains = [
        "swscan.apple.com", "swdist.apple.com", "swdownload.apple.com", "swcdn.apple.com",
        "mesu.apple.com", "updates.cdn-apple.com", "updates-http.cdn-apple.com"
    ]
    static let entries = domains.flatMap { name in
        ["0.0.0.0", "::"].map { "\($0) \(name) # local.xianyu.UpdateSwitch" }
    }

    let path: String
    let installed: Set<String>
    let needsNewline: Bool

    init(path: String = "/private/etc/hosts") throws {
        self.path = path
        let contents = try String(contentsOfFile: path, encoding: .utf8)
        installed = Set(Self.entries).intersection(contents.components(separatedBy: "\n"))
        needsNewline = !contents.isEmpty && !contents.hasSuffix("\n")
    }

    var blocked: Bool { installed.count == Self.entries.count }

    func commands(block: Bool) throws -> [String] {
        if block ? blocked : installed.isEmpty { return [] }
        let file = shellQuote(path)
        let check = "test -f \(file) && test ! -L \(file) || { echo 'hosts 文件类型已变化' >&2; exit 1; }"
        if block {
            guard !needsNewline else {
                throw PreferenceError("\(path) 末尾缺少换行，无法无损追加更新规则。")
            }
            let missing = Self.entries.filter { !installed.contains($0) }
            let rules = missing.map(shellQuote).joined(separator: " ")
            return [check, "/usr/bin/printf '%s\\n' \(rules) >> \(file)"]
        }
        // 每行按完整内容匹配，保留屏蔽期间由用户或其他工具新增的行。
        let edits = Self.entries.map { entry in
            let literal = entry.replacingOccurrences(of: ".", with: "\\.")
            return "-e " + shellQuote("/^\(literal)$/d")
        }
        return [check, "/usr/bin/sed -i '' \(edits.joined(separator: " ")) \(file)"]
    }
}
