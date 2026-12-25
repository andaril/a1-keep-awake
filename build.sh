#!/bin/zsh
set -eu
mkdir -p .build/Awake.iconset Awake.app/Contents/{MacOS,Resources}

# Приложение и генератор иконки собираются независимо.
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/{App,Core,Views}/*.swift -o .build/Awake
swift -module-cache-path .build/cache Tools/Icon.swift
iconutil -c icns .build/Awake.iconset -o Awake.app/Contents/Resources/Awake.icns
cp Info.plist Awake.app/Contents/
mv .build/Awake Awake.app/Contents/MacOS/Awake

# Подписываем готовый пакет для запуска на этом Mac.
codesign --force --sign - Awake.app
codesign --verify --strict Awake.app
