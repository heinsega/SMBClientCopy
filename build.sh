#!/usr/bin/env bash
# File: build.sh
# SMBClientCopy - compile and sign SMBClientCopy.app
# Copyright (C) 2026 heinsega
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

APP_NAME="SMBClientCopy"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

# 固定自签证书：签名身份稳定后，重新编译不会让已授予的「辅助功能」权限失效
SIGN_ID="SMBClientCopy Local"
SIGN_KEYCHAIN="${HOME}/Library/Keychains/smbcopy-signing.keychain-db"
SIGN_KEYCHAIN_PASS="smbcopy"

# 清掉旧产物。若 build 目录里残留不属于当前用户的副本（例如安装包重定位装到这里的 root 属主 App），
# 改名让开并继续，而不是让构建失败。
rm -rf "${APP_BUNDLE}" 2>/dev/null || true
if [ -e "${APP_BUNDLE}" ]; then
    mv "${APP_BUNDLE}" "${APP_BUNDLE}.stale.$(date +%s)" 2>/dev/null || true
fi
rm -rf "${BUILD_DIR}" 2>/dev/null || true
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp Info.plist "${CONTENTS_DIR}/Info.plist"
cp README.md "${RESOURCES_DIR}/README.md"
cp AppIcon.icns "${RESOURCES_DIR}/AppIcon.icns"
cp completion.wav "${RESOURCES_DIR}/completion.wav"

SWIFT_FILES=(src/*.swift)

swiftc \
    -swift-version 5 \
    -target arm64-apple-macos15.0 \
    -O \
    -framework AppKit \
    -framework ApplicationServices \
    -framework CoreGraphics \
    -framework Carbon \
    -framework Foundation \
    "${SWIFT_FILES[@]}" \
    -o "${MACOS_DIR}/${APP_NAME}"

if security find-identity -v -p codesigning "${SIGN_KEYCHAIN}" 2>/dev/null | grep -q "${SIGN_ID}"; then
    security unlock-keychain -p "${SIGN_KEYCHAIN_PASS}" "${SIGN_KEYCHAIN}" >/dev/null
    codesign --force --deep -s "${SIGN_ID}" --keychain "${SIGN_KEYCHAIN}" "${APP_BUNDLE}"
else
    echo "警告: 未找到固定签名证书「${SIGN_ID}」(${SIGN_KEYCHAIN})，回退 ad-hoc 签名；重新构建后系统授权可能失效。"
    codesign --force --deep -s - "${APP_BUNDLE}"
fi

echo "构建成功: ${APP_BUNDLE}"
