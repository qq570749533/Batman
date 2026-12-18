//
//  Batman —— 电池用量页增强（roothide / arm64e 新 ABI）
//
//  注入 com.apple.Preferences，只作用在 BatteryUsageUI.bundle 的
//  BatteryUIController 层级，其余设置页行为保持不变。
//
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>

/// 本体：放开电池用量页的内部条目（BatteryUIController 上的四个开关）
void BMUnlockInstallHooks(void);

/// 汉化：缓存常用类（UILabel/UIButton/UIBarButtonItem/UIViewController）
void BML10nCacheClasses(void);

/// 汉化：给 UIKit setter 挂定向替换钩子（仅在电池用量页层级内生效）
void BML10nInstallHooks(void);

/// 汉化：页面出现的短窗口内做若干次兜底扫描，覆盖异步填充的文案
void BML10nScheduleRescans(void);
