# Batman (roothide)

Batman (roothide)：解锁设置电池页详细电量统计并定向汉化（thin arm64e / RootHide）

## 基本信息

- 包名：`daniel.batman`
- 当前版本：`0.0.2-6`
- 架构：`iphoneos-arm64e`
- 依赖：`mobilesubstrate`
- 构建：GitHub Actions，Intel 免 brew（macos-15-intel）

## 详细说明

在「设置 → 电池」里显示 iOS 隐藏的详细电量统计，并把该页面文案定向汉化。

- 包名：`daniel.batman`
- 注入进程：`Preferences`（过滤器 `com.apple.Preferences`）
- 架构：`arm64e` 新 ABI（`cpusubtype 0x80000002`，不需要 Legacy arm64e Support）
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

`setAttributedText:` 先检测 `NSTextAttachment`，带附件的属性串整串跳过、原样转发，避免替换正文把图标/徽标抹掉导致该行空白。

## 源码结构

纯 Objective-C runtime 实现，不链 CydiaSubstrate / libsubstrate，无探针日志、无常驻定时器。

| 文件 | 职责 |
|---|---|
| `src/BatmanMain.m` | 入口：装钩子、监听 `BatteryUsageUI.bundle` 加载、起有限次兜底扫描 |
| `src/BatmanUnlock.m` | 本体：`BatteryUIController` 四个方法的 runtime 替换 |
| `src/BatmanL10n.m` | 定向汉化：UIKit setter 钩子 + 视图树兜底扫描 + 弹窗翻译 |
| `src/BatmanShared.h` | 三个模块之间的接口声明 |
| `Batman.plist` | MobileSubstrate 注入过滤器（仅 `com.apple.Preferences`） |
| `control` | deb 元数据 |

### 性能相关的两处取舍

- **"是否在电池用量页"的判断带 150ms 缓存**：`setText:` 是 UIKit 最热的写入路径之一，滚动时每秒上千次；每次都遍历窗口控制器树会直接拖慢列表。缓存后同一时刻只付一次遍历代价，页面切换的感知延迟远小于 150ms。
- **兜底扫描只做有限次**：首次提前到 0.05s 以缩短英文闪现窗口，之后 0.2 / 0.5 / 1.2 / 3.0s 各一次即止，不挂常驻定时器；进入页面时对该控制器额外补扫一轮。

## 编译

只有 macOS（Xcode clang）能产出 arm64e 新 ABI；Linux 下 clang 只能出旧 ABI，iOS 15+ 会被 dyld 拒绝。

本地：

```sh
export THEOS=~/theos
make package FINALPACKAGE=1
```

推送到 GitHub 后，`Actions → Build Batman` 自动出包（产物在 `packages/`）。
