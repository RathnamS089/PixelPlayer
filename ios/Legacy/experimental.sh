#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Experimental armv7 build for Xcode installations missing 32-bit SDK stubs.
# The symbol list is an assumption about iOS 6, not an ABI compatibility test.
set -eu
cd "$(dirname "$0")"
out=build/experimental
app=$out/Payload/PixelPlayer.app
mkdir -p "$app"
cp Info.plist "$app/"
sdk=$(xcrun -sdk iphoneos --show-sdk-path)
xcrun -sdk iphoneos clang -isysroot "$sdk" -arch armv7 -miphoneos-version-min=6.1 \
    -Os -Wall -Werror=unguarded-availability -fobjc-arc -c main.m -o "$out/main.o"
stubs=()
stub() {
    local path=$1 name=${1##*/}
    shift
    local file="$out/$name.tbd"
    stubs+=("$file")
    {
        echo '--- !tapi-tbd-v3'
        echo 'archs: [ armv7 ]'
        echo 'platform: ios'
        echo "install-name: $path"
        echo 'exports:'
        echo '  - archs: [ armv7 ]'
        echo '    symbols:'
        printf "      - '%s'\n" "$@"
        echo '...'
    } > "$file"
}
framework() {
    local name=$1
    shift
    stub "/System/Library/Frameworks/$name.framework/$name" "$@"
}
stub /usr/lib/libSystem.B.dylib ___divsi3 ___modsi3 ___stack_chk_fail ___stack_chk_guard _memset _memcpy _arc4random_uniform __NSConcreteStackBlock __dispatch_main_q _dispatch_async
stub /usr/lib/libobjc.A.dylib __objc_empty_cache _objc_{autoreleasePoolPop,autoreleasePoolPush,autoreleaseReturnValue,enumerationMutation,msgSend,msgSendSuper2,msgSend_stret,release,retain,retainAutoreleasedReturnValue,storeStrong} '_OBJC_METACLASS_$_NSObject' '_OBJC_CLASS_$_NSObject'
framework CoreFoundation ___CFConstantStringClassReference
framework CoreGraphics _CGContextFillEllipseInRect _CGContextScaleCTM _CGContextSetLineWidth _CGContextStrokeEllipseInRect _CGRectGetMaxY _CGRectZero
framework AVFoundation _AVAudioSessionCategoryPlayback _AVMetadataCommonKeyArtwork '_OBJC_CLASS_$_AVAudio'{Player,Session} '_OBJC_CLASS_$_AVURLAsset'
framework Foundation _NSSearchPathForDirectoriesInDomains _NSStringFromClass '_OBJC_CLASS_$_NS'{Array,FileManager,MutableArray,NotificationCenter,String,Timer,URL}
framework UIKit _UIApplicationDidBecomeActiveNotification _UIApplicationMain _UIGraphicsGetCurrentContext _UIRectFill \
    '_OBJC_CLASS_$_UI'{Button,Color,Font,Image,Label,Responder,Screen,Slider,SwipeGestureRecognizer,TableView,TableViewCell,View,ViewController,Window} \
    '_OBJC_METACLASS_$_UI'{Responder,View,ViewController}
xcrun ld -arch armv7 -platform_version ios 6.1 6.1 -o "$app/PixelPlayer" "$out/main.o" "${stubs[@]}"
codesign --force -s - --digest-algorithm=sha1,sha256 "$app"
(cd "$out" && zip -qr PixelPlayer-experimental.ipa Payload)
