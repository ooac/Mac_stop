# 更新开关 6.2

在“应用程序”中打开“更新开关”，直接拨动中央实体总闸开关即可“暂停系统更新”或“无损恢复原设置”，按 macOS 提示授权。界面与图标统一采用阳极氧化金属机身与精密总闸设计，自动适配系统深浅外观，下方以原生分组清单直观核对 6 项系统偏好与账户控制状态。参见[界面资源](Artwork.md)。

## 作用范围

应用关闭软件更新的自动下载和 macOS 自动安装，隐藏系统设置更新红点并静默更新通知偏好。当前账户的“通用 → 软件更新”入口会置灰，苹果更新通知启动项会被停用。已运行的通知服务可能持续到下次登录，重新打开系统设置可刷新界面。

更新开关不读取或写入 Shadowrocket 的配置，不修改代理、DNS、VPN 或 hosts。应用退出后不驻留、不自启、不运行定时任务。macOS 仍可以检查更新，终端和直接链接仍可能手动发起更新。应用不会取消已经安排的安装，也不会更改后台安全改进选项，请定期留意安全更新。

## 恢复

再次拨动总闸开关即可还原首次限制前的更新偏好和账户设置。原先关闭的自动安装仍保持关闭，恢复不会触发安装。

系统与账户备份分别保存在 `/Library/Preferences/local.xianyu.UpdateSwitch.plist` 和 `~/Library/Preferences/local.xianyu.UpdateSwitch.account.plist`。请在启用限制的账户里恢复后再卸载。

## 构建与测试

在 Apple 芯片 Mac 上安装 Command Line Tools 后，从项目目录执行以下命令。测试仅操作临时文件与纯逻辑函数，不会修改系统设置：

```sh
./build.sh
swiftc Sources/Preferences.swift Sources/Account.swift Tests/main.swift -o build/tests
build/tests
```

应用输出到 `build/更新开关.app`。
