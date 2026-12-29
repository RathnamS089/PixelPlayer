SDK ?= iphoneos
ifeq ($(SDK),iphonesimulator)
ARCH ?= $(shell uname -m)
TARGET = -mios-simulator-version-min=15.0
else
ARCH ?= armv7
TARGET = -miphoneos-version-min=6.1
endif
APP = build/$(SDK)/PixelPlayer.app
BIN = $(APP)/PixelPlayer
$(BIN): main.m Info.plist Makefile
	mkdir -p $(APP)
	cp Info.plist $(APP)/
	xcrun -sdk $(SDK) clang -isysroot "$$(xcrun -sdk $(SDK) --show-sdk-path)" -arch $(ARCH) $(TARGET) -fobjc-arc -Wall -Os main.m -framework UIKit -framework Foundation -framework AVFoundation -framework QuartzCore -framework CoreGraphics -o $(BIN)
ifeq ($(SDK),iphonesimulator)
	plutil -replace MinimumOSVersion -string 15.0 $(APP)/Info.plist
	plutil -insert UILaunchScreen -dictionary $(APP)/Info.plist
	plutil -insert UIApplicationSceneManifest -xml '<dict><key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict><key>UISceneConfigurationName</key><string>PixelPlayer</string><key>UISceneDelegateClassName</key><string>PlayerScene</string></dict></array></dict></dict>' $(APP)/Info.plist
	codesign --force --sign - $(APP)
endif
