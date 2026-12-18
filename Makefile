TARGET = iphone:clang:16.5:15.0
ARCHS = arm64e
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Batman
Batman_FILES = Batman.m
Batman_FRAMEWORKS = Foundation UIKit
Batman_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-incompatible-pointer-types -Wno-unused-variable -Wno-unused-function -Wno-nullability-completeness -Wno-int-conversion

include $(THEOS_MAKE_PATH)/tweak.mk

# roothide 口径：control 架构字段固定 iphoneos-arm64e
before-package::
	@if [ -f "$(THEOS_STAGING_DIR)/DEBIAN/control" ]; then \
		sed -i '' 's/^Architecture:.*/Architecture: iphoneos-arm64e/' "$(THEOS_STAGING_DIR)/DEBIAN/control"; \
	fi

after-install::
	install.exec "killall -9 Preferences 2>/dev/null || true"
