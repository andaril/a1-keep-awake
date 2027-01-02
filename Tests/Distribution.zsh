#!/bin/zsh
set -euo pipefail

# Маленькие исполняемые файлы проходят реальную подпись и упаковку.
# У теста собственные Info.plist и dist внутри временного каталога.
mkdir -p dist
fixture=$(mktemp -d "$PWD/dist/.test.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture"/{Tools,Resources,Sources/{Core/PrivilegedAccess,Helper,Views,App},dist}
cp Info.plist LICENSE build.sh "$fixture/"
cp Tools/install-distribution.zsh "$fixture/Tools/"
cp .github/scripts/package.zsh "$fixture/"
cp Resources/Awake.icns "$fixture/Resources/"
cd "$fixture"
touch Sources/Core/PrivilegedAccess/GuardProtocol.swift Sources/Views/Stub.swift
print 'print("test")' > Sources/Helper/main.swift
cp Sources/Helper/main.swift Sources/App/main.swift
plutil -replace CFBundleVersion -string 1 Info.plist
plutil -replace CFBundleShortVersionString -string 1 Info.plist
cp Info.plist original.plist
print 'keep' > dist/other.zip
# Для проверки расчёта номера не нужны настоящие теги и доступ к репозиторию.
mkdir bin
cat > bin/git <<'GIT'
#!/bin/zsh
[[ "$1" == tag && "$2" == --list ]] || exit 1
print -l v2 v6 v3 v07 v9-beta v10.1
GIT
chmod +x bin/git
export PATH="$PWD/bin:$PATH"
export GITHUB_OUTPUT="$PWD/output"

check_distribution() {
    local version=$1 archive="a1-Keep-Awake-v$1.zip"
    local app="a1 Keep Awake.app"
    [[ ! -e "$app" && ! -e ".build/$app" && -d "dist/$app" ]] || exit 1
    [[ $(<dist/other.zip) == keep ]] || exit 1
    cmp original.plist Info.plist
    for key in CFBundleVersion CFBundleShortVersionString; do
        [[ $(plutil -extract "$key" raw "dist/$app/Contents/Info.plist") == "$version" ]] || exit 1
    done
    codesign --verify --deep --strict "dist/$app"
    (cd dist && shasum -a 256 -c "$archive.sha256")
    local leftovers=(dist/.build.*(N) .build/**/*.app(N))
    (( ${#leftovers} == 0 )) || exit 1
}

zsh build.sh
check_distribution 1
print 'updated' > LICENSE
zsh build.sh
check_distribution 1
cmp LICENSE "dist/a1 Keep Awake.app/Contents/Resources/LICENSE"
cmp Info.plist "dist/a1 Keep Awake.app/Contents/Info.plist"

plutil -replace CFBundleShortVersionString -string 2 Info.plist
if zsh build.sh; then print -u2 "Пропущено несовпадение версий"; exit 1; fi
cp original.plist Info.plist
check_distribution 1

for branch in develop master; do
    : > "$GITHUB_OUTPUT"
    GITHUB_EVENT_NAME=workflow_dispatch GITHUB_REF="refs/heads/$branch" zsh package.zsh
    [[ $(<"$GITHUB_OUTPUT") == tag=v1 ]] || exit 1
    check_distribution 1
done

# Конфликт с чужой папкой при установке ZIP должен вернуть весь прежний комплект.
export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/master
mkdir dist/a1-Keep-Awake-v7.zip
: > "$GITHUB_OUTPUT"
if zsh package.zsh; then print -u2 "Пропущен конфликт имён"; exit 1; fi
[[ ! -s "$GITHUB_OUTPUT" ]] || exit 1
check_distribution 1
rmdir dist/a1-Keep-Awake-v7.zip
zsh package.zsh
check_distribution 7
[[ $(<"$GITHUB_OUTPUT") == tag=v7 ]] || exit 1
[[ ! -e dist/a1-Keep-Awake-v1.zip && ! -e dist/a1-Keep-Awake-v1.zip.sha256 ]] || exit 1

# Проект может быть старше самого большого релизного тега.
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -replace "$key" -string 8 Info.plist
done
cp Info.plist original.plist
: > "$GITHUB_OUTPUT"
zsh package.zsh
check_distribution 9
[[ $(<"$GITHUB_OUTPUT") == tag=v9 ]] || exit 1
print "Проверены неизменность локальной версии, ручной запуск, номер релиза и откат при сбое"
