#!/bin/bash

# Raycast Script Command: cmux を表示する。cmux が前面にあるときは隠す。
# Raycast でこのコマンドに ⌃⌃（Control 2 回押し）を割り当てて使う。

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Toggle cmux
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🖥️
# @raycast.packageName cmux
# @raycast.description cmux を表示し、前面にあるときは隠す

BUNDLE_ID="com.cmuxterm.app"

# 前面のアプリの bundle id（権限なしで取得できる lsappinfo を使う）
front=$(lsappinfo info -only bundleid "$(lsappinfo front)" | sed -n 's/.*="\(.*\)"/\1/p')

if [ "$front" = "$BUNDLE_ID" ]; then
    # 隠す（初回は Raycast から System Events を操作する許可を求められる）
    osascript -e "tell application \"System Events\" to set visible of (first application process whose bundle identifier is \"$BUNDLE_ID\") to false"
else
    # 起動・表示する（隠れている・最小化されている場合も前面に出す）
    open -b "$BUNDLE_ID"
fi
