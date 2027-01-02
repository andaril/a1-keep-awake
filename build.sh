#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

# Блокировка защищает промежуточные файлы и замену комплекта в dist/.
mkdir -p .build dist
zmodload zsh/system
: >> .build/build.lock
zsystem flock -t 0 -f lockFD .build/build.lock || {
    print -u2 "Не удалось получить блокировку сборки."
    exit 1
}
version=$(plutil -extract CFBundleVersion raw Info.plist)
short=$(plutil -extract CFBundleShortVersionString raw Info.plist)
if [[ ! "$version" =~ '^[1-9][0-9]{0,9}$' || "$version" != <1-2147483647> || "$short" != "$version" ]]; then
    print -u2 "CFBundleVersion и CFBundleShortVersionString должны содержать одно положительное целое число."
    exit 1
fi

if [[ ! -s Resources/Awake.icns ]]; then
    print -u2 "Нет Resources/Awake.icns. Восстановите файл из Git или запустите zsh Tools/generate-icon.sh."
    exit 1
fi

stage=$(mktemp -d dist/.build.XXXXXXXX)
# При ошибке восстановления оставляем резервную копию для ручного возврата.
trap '[[ -d "$stage/previous" ]] || rm -rf -- "$stage"' EXIT
app="$stage/a1 Keep Awake.app"
executable=$(plutil -extract CFBundleExecutable raw Info.plist)
mkdir -p "$app/Contents/"{MacOS,Resources,Helpers}

helper="$app/Contents/Helpers/AwakeHelper"
swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    Sources/Core/PrivilegedAccess/GuardProtocol.swift Sources/Helper/*.swift -o "$helper"
codesign --force --sign - "$helper"
digest=$(/usr/bin/openssl dgst -sha256 -r "$helper")
printf 'enum HelperIdentity { static let sha256 = "%s" }\n' "${digest%% *}" > .build/HelperIdentity.swift

swiftc -O -module-cache-path .build/build-cache -target arm64-apple-macos14.0 \
    -D HAS_HELPER .build/HelperIdentity.swift Sources/{App,Views}/*.swift Sources/Core/**/*.swift -o "$app/Contents/MacOS/$executable"
cp LICENSE Resources/Awake.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"

# Подписываем готовый пакет для запуска на этом Mac.
codesign --force --sign - "$app"
zsh Tools/install-distribution.zsh "$stage" "$version"
