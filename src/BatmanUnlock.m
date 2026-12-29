//
//  本体：电池用量页内部条目解锁
//
//  纯 runtime class_replaceMethod，不走 Logos、不链 libsubstrate，
//  避免在 roothide 环境里引入额外的注入依赖。
//
#import "BatmanShared.h"

static int  imp_BUI_MODE(id self, SEL _cmd)           { return 3; }
static BOOL imp_showRootNodes(id self, SEL _cmd)       { return YES; }
static int  imp_batteryUIType(id self, SEL _cmd)       { return 2; }
static int  imp_batteryUIQueryType(id self, SEL _cmd)  { return 3; }

void BMUnlockInstallHooks(void)
{
    // 注意：不要加「原方法必须存在/签名匹配」守卫。四个开关在原类上
    // 可能并不存在，class_replaceMethod 把它们加到类上本身就是解锁机制；
    // 守卫会让解锁整体失效（0.0.2-5 教训）。
    Class controller = objc_getClass("BatteryUIController");
    if (!controller) return;

    class_replaceMethod(controller, @selector(BUI_MODE),                (IMP)imp_BUI_MODE,           "i@:");
    class_replaceMethod(controller, @selector(showRootNodesInInternal), (IMP)imp_showRootNodes,      "B@:");
    class_replaceMethod(controller, @selector(batteryUIType),           (IMP)imp_batteryUIType,      "i@:");
    class_replaceMethod(controller, @selector(batteryUIQueryType),      (IMP)imp_batteryUIQueryType, "i@:");
}
