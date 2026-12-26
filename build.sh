#!/bin/zsh
set -eu

# Номер хранится в проекте и переживает очистку .build. Блокировка защищает
# общий каталог сборки и счётчик от одновременного запуска двух копий скрипта.
mkdir -p .build
zmodload zsh/system
: >> .build/build.lock
zsystem flock -t 0 -f lockFD .build/build.lock || {
    print -u2 "Не удалось получить блокировку сборки."
    exit 1
}
previous=$(plutil -extract CFBundleVersion raw Info.plist)
if [[ "$previous" != <0-2147483646> ]]; then
    print -u2 "CFBundleVersion должен быть целым неотрицательным числом."
    exit 1
fi
version=$((previous + 1))

app="$(plutil -extract CFBundleName raw Info.plist).app"
executable=$(plutil -extract CFBundleExecutable raw Info.plist)
mkdir -p .build/Awake.iconset "$app/Contents/MacOS" "$app/Contents/Resources"

helper=".build/AwakeHelper"
mkdir -p "$app/Contents/Helpers"
swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    Sources/Core/PrivilegedAccess/GuardProtocol.swift Sources/Helper/*.swift -o "$helper"
codesign --force --sign - "$helper"
digest=$(/usr/bin/openssl dgst -sha256 -r "$helper")
printf 'enum HelperIdentity { static let sha256 = "%s" }\n' "${digest%% *}" > .build/HelperIdentity.swift

# Приложение и генератор иконки собираются независимо.
swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    -D HAS_HELPER .build/HelperIdentity.swift Sources/{App,Views}/*.swift Sources/Core/**/*.swift -o ".build/$executable"
swift -module-cache-path .build/build-cache Tools/Icon.swift
iconutil -c icns .build/Awake.iconset -o "$app/Contents/Resources/Awake.icns"
cp LICENSE "$app/Contents/Resources/"
cp Info.plist .build/NextInfo.plist
plutil -replace CFBundleVersion -string "$version" .build/NextInfo.plist
plutil -replace CFBundleShortVersionString -string "$version" .build/NextInfo.plist
cp .build/NextInfo.plist "$app/Contents/Info.plist"
mv "$helper" "$app/Contents/Helpers/AwakeHelper"
mv ".build/$executable" "$app/Contents/MacOS/$executable"

# Подписываем готовый пакет для запуска на этом Mac.
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

# Фиксируем номер только после успешной проверки подписи всего пакета.
mv .build/NextInfo.plist Info.plist
print "Собрано $app v$version"
