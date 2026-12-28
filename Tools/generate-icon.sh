#!/bin/zsh
set -eu

cd "${0:A:h:h}"
mkdir -p .build Resources
work=$(mktemp -d .build/icon.XXXXXXXX)
trap 'rm -rf "$work"' EXIT

# Прежняя иконка остаётся на месте, пока не готовы все размеры и новый ICNS.
mkdir "$work/Awake.iconset"
swift -module-cache-path .build/icon-cache Tools/Icon.swift "$work/Awake.iconset"
iconutil -c icns "$work/Awake.iconset" -o "$work/Awake.icns"
[[ -s "$work/Awake.icns" ]]
mv "$work/Awake.icns" Resources/Awake.icns
print "Обновлена иконка Resources/Awake.icns"
