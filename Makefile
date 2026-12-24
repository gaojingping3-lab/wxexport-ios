THEOS_PACKAGE_SCHEME ?= rootless
TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = WXExport

WXExport_FILES = \
	Sources/main.m \
	Sources/AppDelegate.m \
	Sources/WXModels.m \
	Sources/WXDatabaseManager.m \
	Sources/WXExportEngine.m \
	Sources/WXAccountListViewController.m \
	Sources/WXContactListViewController.m \
	Sources/WXChatPreviewViewController.m

WXExport_CFLAGS = -fobjc-arc -ISources -Wno-deprecated-declarations -Wno-nullability-completeness
PTRAUTH_FLAG := $(shell clang --target=arm64e-apple-ios15.0 -fno-ptrauth-objc-class-ro -x objective-c -c /dev/null -o /dev/null 2>/dev/null && echo -fno-ptrauth-objc-class-ro)
WXExport_CFLAGS += $(PTRAUTH_FLAG)

WXExport_FRAMEWORKS = UIKit Foundation QuartzCore
WXExport_LIBRARIES = sqlite3
WXExport_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
