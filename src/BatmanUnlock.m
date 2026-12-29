//
//  本体：电池用量页内部条目解锁
//
//  纯 runtime class_replaceMethod，不走 Logos、不链 libsubstrate，
//  避免在 roothide 环境里引入额外的注入依赖。
//
#import "BatmanShared.h"
#import <string.h>

static int  imp_BUI_MODE(id self, SEL _cmd)           { return 3; }
static BOOL imp_showRootNodes(id self, SEL _cmd)       { return YES; }
static int  imp_batteryUIType(id self, SEL _cmd)       { return 2; }
static int  imp_batteryUIQueryType(id self, SEL _cmd)  { return 3; }

// hook 校验：原方法必须真实存在且返回类型编码与假设一致才替换；
// 选择子被系统改名/改签名时跳过，而不是凭空加一个没人调的方法或写坏 ABI。
static void BMReplaceIfMatches(Class cls, SEL sel, IMP imp, const char *encoding, char expectedReturn)
{
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    const char *actual = method_getTypeEncoding(method);
    if (!actual || !*actual) return;
    // 跳过编码里的限定符，只比返回类型（BOOL 在不同 SDK 可能是 B 或 c）
    const char *p = actual;
    while (*p && strchr("rnNoORV", *p)) p++;
    BOOL ok = (*p == expectedReturn) ||
              (expectedReturn == 'B' && (*p == 'B' || *p == 'c'));
    if (!ok) return;
    class_replaceMethod(cls, sel, imp, encoding);
}

void BMUnlockInstallHooks(void)
{
    Class controller = objc_getClass("BatteryUIController");
    if (!controller) return;

    BMReplaceIfMatches(controller, @selector(BUI_MODE),                (IMP)imp_BUI_MODE,           "i@:", 'i');
    BMReplaceIfMatches(controller, @selector(showRootNodesInInternal), (IMP)imp_showRootNodes,      "B@:", 'B');
    BMReplaceIfMatches(controller, @selector(batteryUIType),           (IMP)imp_batteryUIType,      "i@:", 'i');
    BMReplaceIfMatches(controller, @selector(batteryUIQueryType),      (IMP)imp_batteryUIQueryType, "i@:", 'i');
}
