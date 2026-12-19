# 更新开关 6.4

在“应用程序”打开“更新开关”，向左关闭，向右恢复。两次操作都按 macOS 提示完成管理员验证。应用退出后不驻留，不添加自启项或定时任务，不自动重启电脑。

## 关闭后怎么看

- **更新服务尚未停用** 表示已设置停用，但主更新服务仍在本次开机的加载列表里。此时终端仍可能检查更新。方便时重启 Mac，再打开应用查看结果。若仍显示尚未停用，说明服务限制没有生效。
- **系统更新服务已停用** 表示 `launchctl` 报告主更新服务被禁用且未加载。这个状态只说明该服务的情况，无法保证所有安装途径被封锁。
- **部分设置未同步** 表示已保留快照，有设置未达到目标。可以补全限制或恢复原设置。

## 具体影响

关闭自动下载和自动安装 macOS，隐藏更新红点，静默更新通知偏好，限制当前账户的“通用 → 软件更新”入口及更新通知启动项。若正停留在软件更新页，请先离开该页，必要时退出并重开系统设置。已在运行的通知服务可能持续至下次登录。

工具通过 [launchctl](https://man.freebsd.org/cgi/man.cgi?apropos=0&manpath=macOS+27.0&query=launchctl&sektion=1) 设置主服务 `system/com.apple.softwareupdated` 的启动状态。保留系统完整性保护，不强制终止进程，不处理已经安排的安装。

工具依据 [Apple 公布的更新服务器](https://support.apple.com/zh-cn/101555) 在 `/private/etc/hosts` 追加仅匹配以下主机的 IPv4 和 IPv6 规则，每行都有 `# local.xianyu.UpdateSwitch` 标记。

- `swscan.apple.com`、`swdist.apple.com`、`swdownload.apple.com`、`swcdn.apple.com`
- `mesu.apple.com`、`updates.cdn-apple.com`、`updates-http.cdn-apple.com`

这些规则只限制使用本机解析的直连请求。系统设置深层链接仍可能打开更新页，代理、远端解析、缓存和离线安装包仍可能绕过限制。软件更新分发的安全补丁、系统组件及 Xcode 命令行工具可能受影响，请及时恢复检查安全更新。

应用不读写 Shadowrocket 配置，不改变代理、VPN、DNS 服务器或分流规则。

## 恢复

开关恢复后移除工具追加的规则，保留其他 hosts 记录。主服务按原来的启用状态恢复。若显示“更新服务尚未加载”，请重启后复查。原先关闭的自动下载和自动安装仍保持关闭。恢复操作不会触发安装。

系统与账户快照分别存放在 `/Library/Preferences/local.xianyu.UpdateSwitch.plist` 和 `~/Library/Preferences/local.xianyu.UpdateSwitch.account.plist`。兼容 6.3 快照，直接恢复旧版快照不会改动服务或 hosts。请在启用限制的账户里恢复后再卸载。

## 构建与测试

在安装了 Command Line Tools 的 Apple 芯片 Mac 上，从项目目录执行以下命令。测试使用临时偏好、临时 hosts 文件和模拟的 launchctl，不修改系统设置。

```sh
./build.sh
swiftc Sources/Preferences.swift Sources/SystemUpdate.swift Sources/Account.swift Sources/ControlSnapshot.swift Tests/main.swift -o build/tests
build/tests
```

应用输出到 `build/更新开关.app`。参见[界面资源](Artwork.md)。
