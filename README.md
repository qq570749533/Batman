# Batman (roothide)

在「设置 → 电池」里显示 iOS 隐藏的详细电量统计，并把该页面文案定向汉化。

- 包名：`daniel.batman`
- 注入进程：`Preferences`（过滤器 `com.apple.Preferences`）
- 架构：`arm64e`（roothide / rootless）
- 最低系统：iOS 15.0

## 功能

### 本体解锁

替换 `BatteryUIController` 的 4 个方法打开隐藏模式：

| 方法 | 返回值 |
|---|---|
| `BUI_MODE` | 3 |
| `showRootNodesInInternal` | YES |
| `batteryUIType` | 2 |
| `batteryUIQueryType` | 3 |

### 定向汉化

hook 文本 / 标题 / 按钮 / 导航项 / 弹窗，仅在电池用量控制器层级内替换，其他设置页原样保留：

| 原文 | 中文 |
|---|---|
| Total Drain | 电池用量 |
| Active Usage | 前台使用 |
| Background Usage | 后台使用 |
| BATTERY LEVEL | 电池电量 |
| Hide Daemons | 隐藏守护进程 |
| of Battery | 的电量 |

## 文件

- `Batman.m`：单 dylib 实现，纯 Objective-C runtime，不链 CydiaSubstrate / libsubstrate，无探针日志、无常驻定时器。
- `Batman.plist`：MobileSubstrate 注入过滤器。
- `control`：deb 元数据。

## 编译

只有 macOS（Xcode clang）能产出 arm64e 新 ABI；Linux 下 clang 只能出旧 ABI，iOS 15+ 会被 dyld 拒绝。

本地：

```sh
export THEOS=~/theos
make package FINALPACKAGE=1
```

推送到 GitHub 后，`Actions → Build Batman` 自动出包（产物在 `packages/`）。
