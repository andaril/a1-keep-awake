#!/bin/zsh
# Запускать в чистой рабочей копии. build.sh обновляет в ней Info.plist.
set -euo pipefail

[[ $(uname -m) == arm64 ]] || { print -u2 "Требуется Apple silicon"; exit 1; }
previous=$(plutil -extract CFBundleVersion raw Info.plist)
[[ "$previous" == <0-2147483646> ]] || exit 1

# В CI нет локального счётчика предыдущего запуска. Учитываем опубликованные
# номера, чтобы следующий выпуск не зависел от коммита с изменением Info.plist.
tags=$(git tag --list 'v[0-9]*')
for tag in ${(f)tags}; do
    [[ "$tag" =~ '^v[1-9][0-9]*$' ]] || continue
    number=${tag#v}
    [[ ${#number} -le 10 && "$number" == <1-2147483646> ]] || exit 1
    if (( number > previous )); then previous=$number; fi
done

plutil -replace CFBundleVersion -string "$previous" Info.plist
zsh build.sh
version=$((previous + 1))
app="a1 Keep Awake.app"
archive="a1-Keep-Awake-v${version}.zip"
mkdir -p dist
ditto -c -k --keepParent --norsrc "$app" "dist/$archive"

# Проверяем именно то, что получит пользователь после распаковки.
check=$(mktemp -d .build/unpacked.XXXXXXXX)
ditto -x -k "dist/$archive" "$check"
bundle="$check/$app"
codesign --verify --deep --strict "$bundle"
for key in CFBundleVersion CFBundleShortVersionString; do
    [[ $(plutil -extract "$key" raw "$bundle/Contents/Info.plist") == "$version" ]]
done
for binary in MacOS/A1KeepAwake Helpers/AwakeHelper; do
    [[ -x "$bundle/Contents/$binary" ]]
    lipo "$bundle/Contents/$binary" -verify_arch arm64
done
[[ -s "$bundle/Contents/Resources/LICENSE" && -s "$bundle/Contents/Resources/Awake.icns" ]]
digest=$(/usr/bin/openssl dgst -sha256 -r "dist/$archive")
printf '%s  %s\n' "${digest%% *}" "$archive" > "dist/$archive.sha256"
print "Проверен $archive"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    print "tag=v$version" >> "$GITHUB_OUTPUT"
fi
