//
//  Batman 入口
//
//  注入 com.apple.Preferences 后：
//   1. 先装 UIKit 侧文案钩子（基类加载阶段就存在，不必延迟，避免错过早期赋值）；
//   2. 监听 BatteryUsageUI.bundle 加载，bundle 就绪后放开内部条目；
//   3. 起一段有限次的兜底扫描，覆盖异步填充的文案。
//
#import "BatmanShared.h"

static const char *kBundleLoadedObserver = "BatmanBundleLoadedObserver";

static void TryInstallUnlock(void)
{
    if (objc_getClass("BatteryUIController") == nil) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BMUnlockInstallHooks();
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetLocalCenter(),
                                           kBundleLoadedObserver,
                                           (__bridge CFStringRef)NSBundleDidLoadNotification,
                                           NULL);
    });
}

static void OnBatteryUsageBundleLoaded(CFNotificationCenterRef center,
                                       void *observer,
                                       CFStringRef name,
                                       const void *object,
                                       CFDictionaryRef userInfo)
{
    TryInstallUnlock();
}

__attribute__((constructor))
static void BatmanInitialize(void)
{
    @autoreleasepool {
        BML10nCacheClasses();

        // BatteryUsageUI.bundle 只在用户进到"电池"页时才加载，因此以 bundle 加载通知为触发点。
        NSBundle *batteryUsageBundle = [NSBundle bundleWithPath:@"/System/Library/PreferenceBundles/BatteryUsageUI.bundle"];
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(),
                                        kBundleLoadedObserver,
                                        OnBatteryUsageBundleLoaded,
                                        (__bridge CFStringRef)NSBundleDidLoadNotification,
                                        (__bridge CFBundleRef)batteryUsageBundle,
                                        CFNotificationSuspensionBehaviorCoalesce);
        // 注入晚于 BatteryUsageUI 加载时通知不再触发：已加载则立即装
        TryInstallUnlock();

        @try {
            BML10nInstallHooks();
            dispatch_async(dispatch_get_main_queue(), ^{
                // 第一次扫描放到下一个 runloop，等首屏视图树成形
                BML10nScheduleRescans();
            });
        } @catch (NSException *e) {}
    }
}
