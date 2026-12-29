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

// 装前校验已有方法返回类型：系统改返回类型时不硬替换，避免 ABI 不匹配。
// 方法不存在时仍添加（原行为）；整型接受 i/q，布尔接受 B/c。
static void ReplaceIfTypeMatches(Class cls, SEL sel, IMP imp, const char *types, const char *accepted)
{
    Method existing = class_getInstanceMethod(cls, sel);
    if (existing) {
        const char *encoding = method_getTypeEncoding(existing);
        if (!encoding || !strchr(accepted, encoding[0])) return;
    }
    class_replaceMethod(cls, sel, imp, types);
}

void BMUnlockInstallHooks(void)
{
    Class controller = objc_getClass("BatteryUIController");
    if (!controller) return;

    ReplaceIfTypeMatches(controller, @selector(BUI_MODE),                (IMP)imp_BUI_MODE,           "i@:", "iq");
    ReplaceIfTypeMatches(controller, @selector(showRootNodesInInternal), (IMP)imp_showRootNodes,      "B@:", "Bc");
    ReplaceIfTypeMatches(controller, @selector(batteryUIType),           (IMP)imp_batteryUIType,      "i@:", "iq");
    ReplaceIfTypeMatches(controller, @selector(batteryUIQueryType),      (IMP)imp_batteryUIQueryType, "i@:", "iq");
}
