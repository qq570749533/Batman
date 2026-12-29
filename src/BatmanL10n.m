//
//  定向汉化：只在电池用量页（BatteryUsageController）层级内替换文案
//
//  设计取舍：
//  - 走 UIKit setter 钩子而不是遍历视图树，页面渲染时文案就已经是中文，不出现英文闪现；
//  - 每次写入都要判断"是否在电池用量页"，因此判断结果做了短时缓存（见 IsOnTargetView）；
//  - 兜底扫描只覆盖异步填充的少数文案，次数有限，不做常驻定时器。
//
#import "BatmanShared.h"

static NSString *const kBatteryUsageControllerName = @"BatteryUIController";

// 目标控制器所在 bundle 是否已加载（类已注册）。
// 未加载 = 电池页还没进过，此时所有 setter 直接放行，不做 VC 链 / 全窗口 VC 树收集；
// 类一旦注册进程内不反注册，YES 后永久缓存。NO 不缓存，便于 bundle 稍后加载后重新判定。
static BOOL BMTargetLoaded(void)
{
    static BOOL loaded = NO;
    if (loaded) return YES;
    if (objc_getClass([kBatteryUsageControllerName UTF8String]) != nil) {
        loaded = YES;
        return YES;
    }
    return NO;
}

// 常用类引用只取一次，避免高频 setter 路径反复 objc_getClass
static Class gLabelClass;
static Class gButtonClass;
static Class gBarItemClass;
static Class gViewControllerClass;

void BML10nCacheClasses(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLabelClass         = objc_getClass("UILabel");
        gButtonClass        = objc_getClass("UIButton");
        gBarItemClass       = objc_getClass("UIBarButtonItem");
        gViewControllerClass = objc_getClass("UIViewController");
    });
}

static NSDictionary<NSString *, NSString *> *ZhMap(void)
{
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

static NSString *Trimmed(NSString *s)
{
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *LocalizedText(NSString *s)
{
    if (![s isKindOfClass:[NSString class]] || s.length == 0) return s;

    NSString *trimmed = Trimmed(s);
    NSString *hit = ZhMap()[trimmed];
    if (hit) return hit;

    // 形如 “23% of Battery”：保留百分比，只把 “of Battery” 译作 “的电量”
    if ([trimmed containsString:@"of Battery"]) {
        return [trimmed stringByReplacingOccurrencesOfString:@"of Battery" withString:@"的电量"];
    }
    return s;
}

static BOOL ClassIsBatteryUsageController(NSString *className)
{
    return [className isEqualToString:kBatteryUsageControllerName];
}

// 沿 parentViewController 链向上，判断该控制器是否属于电池用量页
static BOOL IsInBatteryUsageChain(UIViewController *vc)
{
    @try {
        NSMutableSet *seen = [NSMutableSet set];
        while (vc && ![seen containsObject:vc]) {
            [seen addObject:vc];
            if (ClassIsBatteryUsageController(NSStringFromClass([vc class]))) return YES;
            UIViewController *parent = [vc parentViewController];
            if (!parent) break;
            vc = parent;
        }
    } @catch (NSException *e) {}
    return NO;
}

// 沿 responder 链找 view 所属控制器
static UIViewController *OwningViewController(id view)
{
    @try {
        id responder = view;
        while (responder) {
            if (gViewControllerClass && [responder isKindOfClass:gViewControllerClass]) {
                return (UIViewController *)responder;
            }
            responder = [responder nextResponder];
        }
    } @catch (NSException *e) {}
    return nil;
}

// 收集窗口层级内全部控制器（弹窗、子控制器、导航栈顶与可见控制器）
static void CollectViewControllers(id vc, NSMutableSet *out)
{
    if (!vc) return;
    @try {
        if (!(gViewControllerClass && [vc isKindOfClass:gViewControllerClass])) return;
        if ([out containsObject:vc]) return;
        [out addObject:vc];

        if ([vc respondsToSelector:@selector(presentedViewController)]) {
            CollectViewControllers([vc presentedViewController], out);
        }
        if ([vc respondsToSelector:@selector(childViewControllers)]) {
            for (id child in [vc childViewControllers]) CollectViewControllers(child, out);
        }
        if ([vc respondsToSelector:@selector(viewControllers)]) {
            for (id child in [vc viewControllers]) CollectViewControllers(child, out);
        }
        if ([vc respondsToSelector:@selector(topViewController)]) {
            CollectViewControllers([vc topViewController], out);
        }
        if ([vc respondsToSelector:@selector(visibleViewController)]) {
            CollectViewControllers([vc visibleViewController], out);
        }
    } @catch (NSException *e) {}
}

// 电池用量控制器当前是否在窗口层级中（电池页压在导航栈里也算）
static BOOL BatteryUsageControllerVisible(void)
{
    if (!BMTargetLoaded()) return NO;
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        UIWindow *window = nil;
        for (UIWindow *candidate in app.windows) {
            if (candidate.isKeyWindow) { window = candidate; break; }
        }
        if (!window) window = app.keyWindow;
        if (!window) return NO;

        NSMutableSet *controllers = [NSMutableSet set];
        CollectViewControllers(window.rootViewController, controllers);
        for (UIViewController *vc in controllers) {
            if (ClassIsBatteryUsageController(NSStringFromClass([vc class]))) return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

static BOOL IsOnTargetViewUncached(id view)
{
    if (!BMTargetLoaded()) return NO;
    return IsInBatteryUsageChain(OwningViewController(view)) || BatteryUsageControllerVisible();
}

// setText: 是 UIKit 里最热的写入路径之一，每次调用都遍历窗口控制器树会拖慢列表滚动。
// 这里把"当前是否在电池用量页"缓存 150ms：页面切换的感知延迟远小于这个间隔，
// 而滚动过程中成千上万次 setText 只付出一次遍历的代价。
static BOOL IsOnTargetView(id view)
{
    static BOOL cachedAnswer;
    static CFAbsoluteTime cachedAt;
    static BOOL refreshing;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - cachedAt < 0.15) return cachedAnswer;
    if (refreshing) return cachedAnswer;   // 遍历过程中被重入，先返回上一次结论

    refreshing = YES;
    cachedAnswer = IsOnTargetViewUncached(view);
    cachedAt = CFAbsoluteTimeGetCurrent();
    refreshing = NO;
    return cachedAnswer;
}

static NSString *LocalizedTextForView(id view, NSString *text)
{
    return IsOnTargetView(view) ? LocalizedText(text) : text;
}

// 属性串里带附件（图标/徽标/缩略图）时整串不碰：替换正文会把附件一起抹掉，表现就是该行空白。
static BOOL HasAttachment(NSAttributedString *t) {
    if (![t isKindOfClass:[NSAttributedString class]] || t.length == 0) return NO;
    __block BOOL found = NO;
    [t enumerateAttribute:NSAttachmentAttributeName
                  inRange:NSMakeRange(0, t.length)
                  options:0
               usingBlock:^(id value, NSRange range, BOOL *stop) {
        if (value) { found = YES; *stop = YES; }
    }];
    return found;
}

// 视图树兜底扫描：覆盖异步填充、绕过 setter 的文案
static void ScanViewsForLocalization(UIView *view)
{
    @try {
        for (UIView *subview in view.subviews) {
            @try {
                if (gLabelClass && [subview isKindOfClass:gLabelClass]) {
                    UILabel *label = (UILabel *)subview;
                    NSString *original = label.text;
                    NSString *localized = LocalizedText(original);
                    if (original.length && ![localized isEqualToString:original]) label.text = localized;
                }
                else if (gButtonClass && [subview isKindOfClass:gButtonClass]) {
                    UIButton *button = (UIButton *)subview;
                    NSString *original = [button titleForState:UIControlStateNormal];
                    NSString *localized = LocalizedText(original);
                    if (original.length && ![localized isEqualToString:original]) {
                        [button setTitle:localized forState:UIControlStateNormal];
                    }
                }
            } @catch (NSException *e) {}
            ScanViewsForLocalization(subview);
        }
    } @catch (NSException *e) {}
}

static void ScanVisibleWindowTrees(void)
{
    @try {
        if (!BatteryUsageControllerVisible()) return;
        UIApplication *app = [UIApplication sharedApplication];
        for (UIWindow *window in app.windows) {
            UIViewController *vc = window.rootViewController;
            while (vc && vc.presentedViewController) vc = vc.presentedViewController;
            if (vc && [vc respondsToSelector:@selector(view)]) ScanViewsForLocalization(vc.view);
        }
    } @catch (NSException *e) {}
}

// 电池用量页出现后，对该控制器自身的视图树补扫若干次（覆盖异步填充的文案）
static void RescanTargetController(UIViewController *vc)
{
    @try {
        if (!vc || !ClassIsBatteryUsageController(NSStringFromClass([vc class]))) return;
        __weak UIViewController *weakVC = vc;
        static const double delays[] = {0.05, 0.15, 0.4, 1.0, 2.5};
        for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @try {
                    UIViewController *strongVC = weakVC;
                    if (strongVC && [strongVC respondsToSelector:@selector(view)]) ScanViewsForLocalization(strongVC.view);
                } @catch (NSException *e) {}
            });
        }
    } @catch (NSException *e) {}
}

void BML10nScheduleRescans(void)
{
    // 首次尽量提前，缩短英文闪现窗口；之后逐步拉长间隔，只做有限次。
    // 这里不再叠加以往"init 里一组 + 每个页面一组"的两份表，避免同一轮页面重复扫描。
    static const double delays[] = {0.05, 0.2, 0.5, 1.2, 3.0};
    for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ ScanVisibleWindowTrees(); });
    }
}

// 弹窗只在由电池用量页弹出时才翻译标题/正文
static Class BatmanAlertControllerClass(void) {
    static Class cls;
    if (!cls) cls = NSClassFromString(@"UIAlertController");
    return cls;
}

static void TranslateAlertIfNeeded(UIViewController *presentingVC, id alert)
{
    @try {
        Class alertClass = BatmanAlertControllerClass();
        if (!alertClass || ![alert isKindOfClass:alertClass]) return;
        if (!IsInBatteryUsageChain(presentingVC) && !BatteryUsageControllerVisible()) return;

        NSString *title = [alert valueForKey:@"title"];
        NSString *message = [alert valueForKey:@"message"];
        NSString *localizedTitle = LocalizedText(title);
        NSString *localizedMessage = LocalizedText(message);

        if (title && localizedTitle && ![localizedTitle isEqualToString:title]) {
            [alert setValue:localizedTitle forKey:@"title"];
        }
        if (message && localizedMessage && ![localizedMessage isEqualToString:message]) {
            [alert setValue:localizedMessage forKey:@"message"];
        }
    } @catch (NSException *e) {}
}

// hook 校验：类/方法/原 IMP/类型编码任一不符就跳过该钩子，不盲目替换；
// 方法若继承自父类（如 UIBarButtonItem.setTitle: 来自 UIBarItem），先在本类
// 加一层同 IMP 的 override 再替换，避免污染父类与兄弟子类。
static BOOL BMMethodBelongsToClass(Class cls, SEL sel)
{
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == sel) { found = YES; break; }
    }
    free(list);
    return found;
}

static void BMHookMethod(Class cls, SEL sel, IMP (^makeReplacement)(IMP original))
{
    if (!cls || !sel || !makeReplacement) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    IMP original = method_getImplementation(method);
    const char *encoding = method_getTypeEncoding(method);
    if (!original || !encoding || !*encoding) return;
    if (!BMMethodBelongsToClass(cls, sel)) {
        if (!class_addMethod(cls, sel, original, encoding)) return;
        method = class_getInstanceMethod(cls, sel);
        if (!method || !BMMethodBelongsToClass(cls, sel)) return;
        if (method_getImplementation(method) != original) return;
    }
    IMP replacement = makeReplacement(original);
    if (!replacement || replacement == original) return;
    method_setImplementation(method, replacement);
}

void BML10nInstallHooks(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    @try {
        BMHookMethod(gLabelClass, @selector(setText:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, NSString *text) {
                ((void (*)(id, SEL, NSString *))original)(self, @selector(setText:), LocalizedTextForView(self, text));
            });
        });

        BMHookMethod(gLabelClass, @selector(setAttributedText:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, NSAttributedString *attributed) {
                // 带附件的属性串整串跳过，避免替换正文把图标/徽标抹掉导致该行空白。
                if (HasAttachment(attributed)) {
                    ((void (*)(id, SEL, id))original)(self, @selector(setAttributedText:), attributed);
                    return;
                }
                NSString *plain = [attributed string];
                NSString *localized = LocalizedTextForView(self, plain ?: @"");
                if (attributed && plain && ![localized isEqualToString:plain]) {
                    NSMutableAttributedString *mutable = [attributed mutableCopy];
                    [mutable replaceCharactersInRange:NSMakeRange(0, [mutable length]) withString:localized];
                    ((void (*)(id, SEL, id))original)(self, @selector(setAttributedText:), mutable);
                    return;
                }
                ((void (*)(id, SEL, id))original)(self, @selector(setAttributedText:), attributed);
            });
        });

        BMHookMethod(gButtonClass, @selector(setTitle:forState:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, NSString *title, NSUInteger state) {
                ((void (*)(id, SEL, NSString *, NSUInteger))original)(self, @selector(setTitle:forState:), LocalizedTextForView(self, title), state);
            });
        });

        BMHookMethod(gBarItemClass, @selector(setTitle:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, NSString *title) {
                ((void (*)(id, SEL, NSString *))original)(self, @selector(setTitle:), LocalizedTextForView(self, title));
            });
        });

        BMHookMethod(gViewControllerClass, @selector(presentViewController:animated:completion:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, UIViewController *vc, BOOL animated, void (^completion)(void)) {
                @try { TranslateAlertIfNeeded(self, vc); } @catch (NSException *e) {}
                ((void (*)(id, SEL, UIViewController *, BOOL, void (^)(void)))original)(self, @selector(presentViewController:animated:completion:), vc, animated, completion);
            });
        });

        BMHookMethod(gViewControllerClass, @selector(viewDidAppear:), ^IMP(IMP original) {
            return imp_implementationWithBlock(^(id self, BOOL animated) {
                ((void (*)(id, SEL, BOOL))original)(self, @selector(viewDidAppear:), animated);
                @try { RescanTargetController(self); } @catch (NSException *e) {}
            });
        });
    } @catch (NSException *e) {}
    });
}
