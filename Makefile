TARGET = iphone:clang:16.5:15.0
ARCHS = arm64e
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Batman

# 本体解锁（BatmanUnlock.m）与定向汉化（BatmanL10n.m）拆开，入口只负责编排
Batman_FILES = src/BatmanMain.m src/BatmanUnlock.m src/BatmanL10n.m
Batman_FRAMEWORKS = Foundation UIKit
Batman_CFLAGS = -Os -fobjc-arc -Isrc -Wno-deprecated-declarations -Wno-nullability-completeness

Batman_LDFLAGS = -dead_strip

include $(THEOS_MAKE_PATH)/tweak.mk

# control 里已写死 Architecture，这里保证被 theos 重写后仍是 iphoneos-arm64e
# （sed -i.bak 兼容 Linux 与 macOS，不再依赖 BSD 的 sed -i ''）
before-package::
	@if [ -f "$(THEOS_STAGING_DIR)/DEBIAN/control" ]; then \
		sed -i.bak 's/^Architecture:.*/Architecture: iphoneos-arm64e/' "$(THEOS_STAGING_DIR)/DEBIAN/control"; \
		rm -f "$(THEOS_STAGING_DIR)/DEBIAN/control.bak"; \
	fi

after-install::
	install.exec "killall -9 Preferences 2>/dev/null || true"
