// Batman 单 dylib 合并版：本体解锁（纯 runtime class_replaceMethod）+ 定向汉化（纯 runtime）
// 不使用 Logos %hook，不链 CydiaSubstrate / libsubstrate；无探针日志、无常驻定时器。
// 注入 Preferences，仅在电池用量控制器 BatteryUIController 层级内替换文案，其他设置页原样保留。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// ==================== 本体：电池用量内部条目解锁（去除 Demo 保存按钮，其余保留） ====================

static int  imp_BUI_MODE(id self, SEL _cmd)            { return 3; }
static BOOL imp_showRootNodes(id self, SEL _cmd)       { return YES; }
static int  imp_batteryUIType(id self, SEL _cmd)       { return 2; }
static int  imp_batteryUIQueryType(id self, SEL _cmd)  { return 3; }

static void InstallBatteryHooks(void) {
    Class c = objc_getClass("BatteryUIController");
    if (!c) return;
    class_replaceMethod(c, @selector(BUI_MODE),               (IMP)imp_BUI_MODE,          "i@:");
    class_replaceMethod(c, @selector(showRootNodesInInternal), (IMP)imp_showRootNodes,    "B@:");
    class_replaceMethod(c, @selector(batteryUIType),            (IMP)imp_batteryUIType,    "i@:");
    class_replaceMethod(c, @selector(batteryUIQueryType),      (IMP)imp_batteryUIQueryType, "i@:");
}

// ==================== 定向汉化 ====================

static NSString *const kTargetVC = @"BatteryUIController";

// 常用类引用一次性缓存，避免 setter 高频路径反复 objc_getClass
static Class gLabCls;
static Class gBtnCls;
static Class gItemCls;
static Class gVCCls;

static void CacheCommonClasses(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLabCls = objc_getClass("UILabel");
        gBtnCls = objc_getClass("UIButton");
        gItemCls = objc_getClass("UIBarButtonItem");
        gVCCls  = objc_getClass("UIViewController");
    });
}

static NSArray<NSString *> *TargetClassNames(void) {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ names = @[ kTargetVC ]; });
    return names;
}

static BOOL ClassInTarget(NSString *cls) {
    return [TargetClassNames() containsObject:cls];
}

static NSDictionary<NSString *, NSString *> *ZhMap(void) {
    static NSDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Active Usage":     @"前台使用",
            @"Background Usage": @"后台使用",
            @"BATTERY LEVEL":    @"电池电量",
            @"Hide Daemons":     @"隐藏守护进程",
            @"Total Drain":      @"电池用量",
        };
    });
    return map;
}

static NSString *Trimmed(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *ZhTarget(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length == 0) return s;
    NSString *t = Trimmed(s);

    NSString *hit = ZhMap()[t];
    if (hit) return hit;

    // 形如 “23% of Battery”：保留前面的百分比/数字，仅把 “of Battery” 译作 “的电量”
    if ([t containsString:@"of Battery"]) {
        return [t stringByReplacingOccurrencesOfString:@"of Battery" withString:@"的电量"];
    }
    return s;
}

// 沿父控制器链向上，判断是否属于电池用量页
static BOOL IsTargetVCChain(UIViewController *vc) {
    @try {
        NSMutableSet *seen = [NSMutableSet set];
        while (vc && ![seen containsObject:vc]) {
            [seen addObject:vc];
            if (ClassInTarget(NSStringFromClass([vc class]))) return YES;
            UIViewController *p = [vc parentViewController];
            if (!p) break;
            vc = p;
        }
    } @catch (NSException *e) {}
    return NO;
}

// 沿 responder 链找所属控制器
static UIViewController *OwningVC(id view) {
    @try {
        id r = view;
        while (r) {
            if (gVCCls && [r isKindOfClass:gVCCls]) return (UIViewController *)r;
            r = [r nextResponder];
        }
    } @catch (NSException *e) {}
    return nil;
}

// 收集窗口层级内全部控制器（含 presented、子控制器、导航栈顶/可见控制器）
static void CollectVCs(id vc, NSMutableSet *out) {
    if (!vc) return;
    @try {
        if (!(gVCCls && [vc isKindOfClass:gVCCls])) return;
        if ([out containsObject:vc]) return;
        [out addObject:vc];
        if ([vc respondsToSelector:@selector(presentedViewController)] && [vc presentedViewController])
            CollectVCs([vc presentedViewController], out);
        if ([vc respondsToSelector:@selector(childViewControllers)])
            for (id c in [vc childViewControllers]) CollectVCs(c, out);
        if ([vc respondsToSelector:@selector(viewControllers)])
            for (id c in [vc viewControllers]) CollectVCs(c, out);
        if ([vc respondsToSelector:@selector(topViewController)])
            CollectVCs([vc topViewController], out);
        if ([vc respondsToSelector:@selector(visibleViewController)])
            CollectVCs([vc visibleViewController], out);
    } @catch (NSException *e) {}
}

// 当前窗口是否存在电池用量控制器：宽遍历导航栈/子控制器/弹窗，
// 电池页压在导航栈内时也能命中（与正常基线包判定一致）。
static BOOL TargetVisibleNow(void) {
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        UIWindow *w = nil;
        for (UIWindow *cw in app.windows) { if (cw.isKeyWindow) { w = cw; break; } }
        if (!w) w = app.keyWindow;
        if (!w) return NO;
        NSMutableSet *set = [NSMutableSet set];
        CollectVCs(w.rootViewController, set);
        for (UIViewController *vc in set)
            if (ClassInTarget(NSStringFromClass([vc class]))) return YES;
    } @catch (NSException *e) {}
    return NO;
}

static BOOL OnTarget(id view) {
    if (IsTargetVCChain(OwningVC(view))) return YES;
    return TargetVisibleNow();
}

static NSString *ZhForView(id view, NSString *s) {
    return OnTarget(view) ? ZhTarget(s) : s;
}

// 视图树兜底扫描
static void WalkViewsZh(UIView *view) {
    @try {
        for (UIView *sv in view.subviews) {
            @try {
                if (gLabCls && [sv isKindOfClass:gLabCls]) {
                    UILabel *lb = (UILabel *)sv;
                    NSString *o = lb.text;
                    NSString *n = ZhTarget(o);
                    if (o.length && ![n isEqualToString:o]) lb.text = n;
                } else if (gBtnCls && [sv isKindOfClass:gBtnCls]) {
                    UIButton *b = (UIButton *)sv;
                    NSString *o = [b titleForState:UIControlStateNormal];
                    NSString *n = ZhTarget(o);
                    if (o.length && ![n isEqualToString:o]) [b setTitle:n forState:UIControlStateNormal];
                }
            } @catch (NSException *e) {}
            WalkViewsZh(sv);
        }
    } @catch (NSException *e) {}
}

// 白名单控制器出现后，多次扫描其视图树，覆盖异步填充的文案（首次尽量提前，缩短英文闪现窗口）
static void RescanTargetVC(UIViewController *vc) {
    @try {
        if (!vc || !ClassInTarget(NSStringFromClass([vc class]))) return;
        static const double delays[5] = {0.05, 0.15, 0.4, 1.0, 2.5};
        for (int i = 0; i < 5; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @try { if ([vc respondsToSelector:@selector(view)]) WalkViewsZh(vc.view); }
                @catch (NSException *e) {}
            });
        }
    } @catch (NSException *e) {}
}

// 启动后短时段内的兜底扫描：仅当电池用量控制器可见时，遍历各窗口视图树回写定向文本
static void ScheduledRescan(void) {
    @try {
        if (!TargetVisibleNow()) return;
        UIApplication *app = [UIApplication sharedApplication];
        for (UIWindow *w in app.windows) {
            UIViewController *vc = w.rootViewController;
            while (vc && vc.presentedViewController) vc = vc.presentedViewController;
            if (vc && [vc respondsToSelector:@selector(view)]) WalkViewsZh(vc.view);
        }
    } @catch (NSException *e) {}
}

// 弹窗仅在由电池用量页弹出时才翻译其标题/正文
static void TranslateAlert(UIViewController *presentingVC, id alert) {
    @try {
        Class alertCls = NSClassFromString(@"UIAlertController");
        if (!alertCls || ![alert isKindOfClass:alertCls]) return;
        if (!IsTargetVCChain(presentingVC) && !TargetVisibleNow()) return;
        NSString *title = [alert valueForKey:@"title"];
        NSString *msg   = [alert valueForKey:@"message"];
        NSString *nt = ZhTarget(title);
        NSString *nm = ZhTarget(msg);
        if (title && nt && ![nt isEqualToString:title]) [alert setValue:nt forKey:@"title"];
        if (msg   && nm && ![nm isEqualToString:msg])   [alert setValue:nm   forKey:@"message"];
    } @catch (NSException *e) {}
}

static void InstallUIHooks(void) {
    @try {
        Method m1 = class_getInstanceMethod(gLabCls, @selector(setText:));
        if (m1) {
            IMP orig = method_getImplementation(m1);
            method_setImplementation(m1, imp_implementationWithBlock(^(id self, NSString *t) {
                ((void(*)(id, SEL, NSString*))orig)(self, @selector(setText:), ZhForView(self, t));
            }));
        }
        Method m2 = class_getInstanceMethod(gLabCls, @selector(setAttributedText:));
        if (m2) {
            IMP orig = method_getImplementation(m2);
            method_setImplementation(m2, imp_implementationWithBlock(^(id self, NSAttributedString *a) {
                NSString *o = [a string];
                NSString *n = ZhForView(self, o ?: @"");
                if (a && o && ![n isEqualToString:o]) {
                    NSMutableAttributedString *mu = [a mutableCopy];
                    [mu replaceCharactersInRange:NSMakeRange(0, [mu length]) withString:n];
                    ((void(*)(id, SEL, id))orig)(self, @selector(setAttributedText:), mu);
                    return;
                }
                ((void(*)(id, SEL, id))orig)(self, @selector(setAttributedText:), a);
            }));
        }

        Method m3 = class_getInstanceMethod(gBtnCls, @selector(setTitle:forState:));
        if (m3) {
            IMP orig = method_getImplementation(m3);
            method_setImplementation(m3, imp_implementationWithBlock(^(id self, NSString *t, NSUInteger st) {
                ((void(*)(id, SEL, NSString*, NSUInteger))orig)(self, @selector(setTitle:forState:), ZhForView(self, t), st);
            }));
        }

        Method m4 = class_getInstanceMethod(gItemCls, @selector(setTitle:));
        if (m4) {
            IMP orig = method_getImplementation(m4);
            method_setImplementation(m4, imp_implementationWithBlock(^(id self, NSString *t) {
                ((void(*)(id, SEL, NSString*))orig)(self, @selector(setTitle:), ZhForView(self, t));
            }));
        }

        Method m5 = class_getInstanceMethod(gVCCls, @selector(presentViewController:animated:completion:));
        if (m5) {
            IMP orig = method_getImplementation(m5);
            method_setImplementation(m5, imp_implementationWithBlock(^(id self, UIViewController *vc, BOOL anim, void (^comp)(void)) {
                @try { TranslateAlert(self, vc); } @catch (NSException *e) {}
                ((void(*)(id, SEL, UIViewController *, BOOL, void (^)(void)))orig)(self, @selector(presentViewController:animated:completion:), vc, anim, comp);
            }));
        }
        Method m6 = class_getInstanceMethod(gVCCls, @selector(viewDidAppear:));
        if (m6) {
            IMP orig = method_getImplementation(m6);
            method_setImplementation(m6, imp_implementationWithBlock(^(id self, BOOL anim) {
                ((void(*)(id, SEL, BOOL))orig)(self, @selector(viewDidAppear:), anim);
                @try { RescanTargetVC(self); } @catch (NSException *e) {}
            }));
        }
    } @catch (NSException *e) {}
}

// ==================== 加载：bundle 加载后挂本体；延迟挂汉化钩子 ====================

static char *bundleLoadedObserver = "BM";
static void BatteryUsageUIBundleLoadedNotificationFired(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    if (objc_getClass("BatteryUIController") == nil) return;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        InstallBatteryHooks();
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetLocalCenter(), bundleLoadedObserver, (__bridge CFStringRef)NSBundleDidLoadNotification, NULL);
    });
}

__attribute__((constructor))
static void init(void) {
    @autoreleasepool {
        CacheCommonClasses();

        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), bundleLoadedObserver, BatteryUsageUIBundleLoadedNotificationFired, (__bridge CFStringRef)NSBundleDidLoadNotification, (__bridge CFBundleRef)[NSBundle bundleWithPath:@"/System/Library/PreferenceBundles/BatteryUsageUI.bundle"], CFNotificationSuspensionBehaviorCoalesce);

        @try {
            // 基类在加载阶段已存在，直接安装钩子，不再延迟 0.3s 错过早期赋值
            InstallUIHooks();

            // 立即补扫一次，随后前置加密多次兜底，缩短英文闪现窗口
            dispatch_async(dispatch_get_main_queue(), ^{ ScheduledRescan(); });
            static const double delays[5] = {0.1, 0.3, 0.7, 1.5, 3.0};
            for (int i = 0; i < 5; i++) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ ScheduledRescan(); });
            }
        } @catch (NSException *e) {}
    }
}
