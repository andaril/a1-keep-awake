#!/bin/zsh
set -eu
app="$(plutil -extract CFBundleName raw Info.plist).app"
executable=$(plutil -extract CFBundleExecutable raw Info.plist)
mkdir -p .build/Awake.iconset "$app/Contents/MacOS" "$app/Contents/Resources"

# Приложение и генератор иконки собираются независимо.
swiftc -O -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/{App,Core,Views}/*.swift -o ".build/$executable"
swift -module-cache-path .build/cache Tools/Icon.swift
iconutil -c icns .build/Awake.iconset -o "$app/Contents/Resources/Awake.icns"
cp LICENSE "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
mv ".build/$executable" "$app/Contents/MacOS/$executable"

# Подписываем готовый пакет для запуска на этом Mac.
codesign --force --sign - "$app"
codesign --verify --strict "$app"
