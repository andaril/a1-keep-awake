#!/bin/zsh
set -euo pipefail

[[ $(uname -m) == arm64 ]] || { print -u2 "Требуется Apple silicon"; exit 1; }
version=$(plutil -extract CFBundleVersion raw Info.plist)

# Ручная проверка в любой ветке использует тот же номер, что и локальная сборка.
if [[ ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_REF:-} == refs/heads/master ]]; then
    [[ "$version" =~ '^[1-9][0-9]{0,9}$' && "$version" == <1-2147483646> ]] || exit 1
    [[ $(plutil -extract CFBundleShortVersionString raw Info.plist) == "$version" ]] || exit 1
    tags=$(git tag --list 'v[0-9]*')
    for tag in ${(f)tags}; do
        [[ "$tag" =~ '^v[1-9][0-9]*$' ]] || continue
        number=${tag#v}
        [[ ${#number} -le 10 && "$number" == <1-2147483646> ]] || exit 1
        if (( number > version )); then version=$number; fi
    done
    version=$((version + 1))

    # Новый номер нужен только для релизного пакета. Возвращаем исходник и при сбое.
    original=$(mktemp ./Info.plist.XXXXXXXX)
    cp -p Info.plist "$original"
    trap 'mv -f "$original" Info.plist' EXIT
    for key in CFBundleVersion CFBundleShortVersionString; do
        plutil -replace "$key" -string "$version" Info.plist
    done
fi

zsh build.sh
archive="a1-Keep-Awake-v${version}.zip"
[[ -d "dist/a1 Keep Awake.app" && -s "dist/$archive" && -s "dist/$archive.sha256" ]] || exit 1
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    print "tag=v$version" >> "$GITHUB_OUTPUT"
fi
