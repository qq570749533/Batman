//
//  本体：电池用量页内部条目解锁
//
//  纯 runtime class_replaceMethod，不走 Logos、不链 libsubstrate，
//  避免在 roothide 环境里引入额外的注入依赖。
//
#import "BatmanShared.h"
#import <objc/runtime.h>

static int  imp_BUI_MODE(id self, SEL _cmd)           { return 3; }
static BOOL imp_showRootNodes(id self, SEL _cmd)       { return YES; }
static int  imp_batteryUIType(id self, SEL _cmd)       { return 2; }
static int  imp_batteryUIQueryType(id self, SEL _cmd)  { return 3; }

void BMUnlockInstallHooks(void)
{
    Class controller = objc_getClass("BatteryUIController");
    if (!controller) return;

    class_replaceMethod(controller, @selector(BUI_MODE),                (IMP)imp_BUI_MODE,           "i@:");
    class_replaceMethod(controller, @selector(showRootNodesInInternal), (IMP)imp_showRootNodes,      "B@:");
    class_replaceMethod(controller, @selector(batteryUIType),           (IMP)imp_batteryUIType,      "i@:");
    class_replaceMethod(controller, @selector(batteryUIQueryType),      (IMP)imp_batteryUIQueryType, "i@:");
}
