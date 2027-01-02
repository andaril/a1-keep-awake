#!/bin/zsh
# Вызывается из build.sh под общей блокировкой сборки.
set -euo pipefail
stage=$1
version=$2
[[ "$stage" == dist/.build.???????? && -d "$stage" && ! -L "$stage" && "$version" == <1-2147483647> ]] || exit 1
app="a1 Keep Awake.app"
archive="a1-Keep-Awake-v${version}.zip"
bundle="$stage/$app"
codesign --verify --deep --strict "$bundle"
ditto -c -k --keepParent --norsrc "$bundle" "$stage/$archive"
(
    cd "$stage"
    shasum -a 256 "$archive" > "$archive.sha256"
    shasum -a 256 -c "$archive.sha256"
)

# Проверяем именно то, что получит пользователь после распаковки.
ditto -x -k "$stage/$archive" "$stage/check"
bundle="$stage/check/$app"
codesign --verify --deep --strict "$bundle"
cmp Info.plist "$bundle/Contents/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
    [[ $(plutil -extract "$key" raw "$bundle/Contents/Info.plist") == "$version" ]] || exit 1
done
[[ $(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist") == net.andaril.keepawake ]] || exit 1
for binary in MacOS/A1KeepAwake Helpers/AwakeHelper; do
    [[ -x "$bundle/Contents/$binary" ]] || exit 1
    lipo "$bundle/Contents/$binary" -verify_arch arm64
done
[[ -s "$bundle/Contents/Resources/LICENSE" && -s "$bundle/Contents/Resources/Awake.icns" ]] || exit 1

if [[ -e "dist/$app" ]]; then
    [[ ! -L "dist/$app" && $(plutil -extract CFBundleIdentifier raw "dist/$app/Contents/Info.plist") == net.andaril.keepawake ]] || exit 1
    processes=$(ps -ax -o comm=)
    if grep -Fx "$PWD/dist/$app/Contents/MacOS/A1KeepAwake" <<< "$processes" >/dev/null; then
        print -u2 "Завершите запущенную копию из dist/ и повторите сборку."
        exit 1
    fi
fi

# При сбое замены возвращаем весь предыдущий комплект, даже если номер не изменился.
backup="$stage/previous"
mkdir "$backup"
installed=()
restore_distribution() {
    for name in "${installed[@]}"; do
        mv "dist/$name" "$stage/" || return 1
    done
    for old in "$backup"/*(N); do
        mv "$old" dist/ || return 1
    done
    rmdir "$backup"
}
trap restore_distribution EXIT
for old in "dist/$app"(N) dist/a1-Keep-Awake-v<1->.zip(N.) dist/a1-Keep-Awake-v<1->.zip.sha256(N.); do
    mv "$old" "$backup/"
done
for name in "$app" "$archive" "$archive.sha256"; do
    [[ ! -e "dist/$name" && ! -L "dist/$name" ]] || exit 1
    mv "$stage/$name" dist/
    installed+=("$name")
done
trap - EXIT
rm -rf -- "$backup"
print "Проверены dist/$app v$version, ZIP и SHA-256"
