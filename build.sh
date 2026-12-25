#!/bin/zsh
set -eu
app="$(plutil -extract CFBundleName raw Info.plist).app"
executable=$(plutil -extract CFBundleExecutable raw Info.plist)
mkdir -p .build/Awake.iconset "$app/Contents/MacOS" "$app/Contents/Resources"

helper="$app/Contents/Helpers/AwakeHelper"
mkdir -p "$app/Contents/Helpers"
swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    Sources/Core/GuardProtocol.swift Helper/*.swift -o "$helper"
codesign --force --sign - "$helper"
digest=$(/usr/bin/openssl dgst -sha256 -r "$helper")
printf 'enum HelperIdentity { static let sha256 = "%s" }\n' "${digest%% *}" > .build/HelperIdentity.swift

# Приложение и генератор иконки собираются независимо.
swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    -D HAS_HELPER .build/HelperIdentity.swift Sources/{App,Core,Views}/*.swift -o ".build/$executable"
swift -module-cache-path .build/build-cache Tools/Icon.swift
iconutil -c icns .build/Awake.iconset -o "$app/Contents/Resources/Awake.icns"
cp LICENSE "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
mv ".build/$executable" "$app/Contents/MacOS/$executable"

# Подписываем готовый пакет для запуска на этом Mac.
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
