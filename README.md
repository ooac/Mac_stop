# 更新开关 6.5

在“应用程序”打开“更新开关”，向左关闭，向右恢复。两次操作都按 macOS 提示完成管理员验证。应用退出后不驻留，不添加自启项或定时任务，不自动重启电脑。

## 开关控制的六项设置

开关向左时，关闭自动下载和自动安装 macOS，设置隐藏更新红点、静默更新通知，限制当前账户的“通用 → 软件更新”入口和下列更新域名的直连。若正在查看软件更新页，离开该页或重开系统设置后再查看红点和入口。

- **自动下载和安装已关闭** 表示这六项设置均已写入。再次拨动开关即可恢复原设置。
- **部分设置未同步** 表示已保留快照，但受控设置或快照不完整。可选择补全限制或恢复原设置。
- **系统服务** 单独显示主更新服务和通知服务的实时状态。macOS 可以在开机或登录时重新启动它们。服务处于运行中不代表已开启自动下载或安装。

6.5 不再尝试停用两项系统服务。它们的运行状态不影响开关，也不会触发补全或重启提示。系统仍可能检查更新，工具不会取消已经安排的安装。

## 直连规则与适用范围

工具依据 [Apple 公布的更新服务器](https://support.apple.com/zh-cn/101555) 在 `/private/etc/hosts` 追加仅匹配以下主机的 IPv4 和 IPv6 规则，每行都有 `# local.xianyu.UpdateSwitch` 标记。

- `swscan.apple.com`、`swdist.apple.com`、`swdownload.apple.com`、`swcdn.apple.com`
- `mesu.apple.com`、`updates.cdn-apple.com`、`updates-http.cdn-apple.com`

这些规则只限制使用本机解析的直连请求。系统设置深层链接仍可能打开更新页，代理、远端解析、缓存和离线安装包仍可能绕过限制。软件更新分发的安全补丁、系统组件及 Xcode 命令行工具可能受影响，请及时恢复检查安全更新。

应用不读写 Shadowrocket 配置，不改变代理、VPN、DNS 服务器或分流规则。

## 恢复

恢复时只移除本工具追加的域名规则，保留其他 hosts 记录。自动下载和自动安装会恢复到首次限制前的状态，原先关闭的开关仍保持关闭。恢复操作不会触发安装。

系统与账户快照分别存放在 `/Library/Preferences/local.xianyu.UpdateSwitch.plist` 和 `~/Library/Preferences/local.xianyu.UpdateSwitch.account.plist`。6.5 可直接恢复 6.3 和 6.4 的快照。只有恢复旧快照时才会按原记录还原相关服务启动设置。请在首次启用限制的账户中恢复后再卸载。

## 构建与测试

在安装了 Command Line Tools 的 Apple 芯片 Mac 上，从项目目录执行以下命令。测试使用临时偏好、临时 hosts 文件和模拟的 launchctl，不修改系统设置。

```sh
./build.sh
swiftc Sources/Preferences.swift Sources/SystemUpdate.swift Sources/Account.swift Sources/ControlSnapshot.swift Tests/main.swift -o build/tests
build/tests
```

应用输出到 `build/更新开关.app`。参见[界面资源](Artwork.md)。
