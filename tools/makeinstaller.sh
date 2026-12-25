#!/usr/bin/env bash
# SMBClientCopy - build macOS installer package
# Copyright (C) 2026 heinsega
# SPDX-License-Identifier: GPL-3.0-or-later
# 生成安装包：dist/SMBClientCopy-<版本>.pkg（把 SMBClientCopy.app 装到 /Applications，并自动启动一次引导授权）
# 用法：./tools/makeinstaller.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="SMBClientCopy"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
DIST="dist"
STAGE="${DIST}/stage"
SCRIPTS="${DIST}/scripts"
RES="${DIST}/res"
COMPONENT="${DIST}/${APP_NAME}-component.pkg"
FINAL_PKG="${DIST}/${APP_NAME}-${VERSION}.pkg"

# 1. 先构建并签名 App（固定自签证书由 build.sh 处理）
./build.sh

# 2. 准备载荷与安装脚本
rm -rf "${DIST}"
mkdir -p "${STAGE}" "${SCRIPTS}" "${RES}"
cp -R "build/${APP_NAME}.app" "${STAGE}/"

cat > "${SCRIPTS}/postinstall" <<'POST'
#!/bin/bash
# 安装后：结束仍在运行的旧副本，并以当前登录用户身份启动一次（首次启动会弹辅助功能授权提示）
APP="/Applications/SMBClientCopy.app"
LOG="/var/log/SMBClientCopy-install.log"
exec >>"${LOG}" 2>&1
echo "=== $(date '+%F %T') postinstall start: app exists=$([ -d "${APP}" ] && echo yes || echo no)"
/usr/bin/pkill -x SMBClientCopy 2>/dev/null || true
CONSOLE_USER=$(/usr/bin/stat -f "%Su" /dev/console 2>/dev/null || echo "")
if [ -n "${CONSOLE_USER}" ] && [ "${CONSOLE_USER}" != "root" ] && [ -d "${APP}" ]; then
    UID_NUM=$(/usr/bin/id -u "${CONSOLE_USER}" 2>/dev/null || echo "")
    echo "console user=${CONSOLE_USER} uid=${UID_NUM}"
    if [ -n "${UID_NUM}" ]; then
        /bin/launchctl asuser "${UID_NUM}" /usr/bin/sudo -u "${CONSOLE_USER}" /usr/bin/open -g "${APP}"
        echo "launchctl+sudo open rc=$?"
        if ! /usr/bin/pgrep -x SMBClientCopy >/dev/null 2>&1; then
            /bin/launchctl asuser "${UID_NUM}" /bin/su "${CONSOLE_USER}" -c "/usr/bin/open -g '${APP}'"
            echo "launchctl+su open rc=$?"
        fi
    fi
fi
echo "=== postinstall end: running=$(/usr/bin/pgrep -x SMBClientCopy | tr '\n' ' ')"
exit 0
POST
chmod +x "${SCRIPTS}/postinstall"

# 3. 组件包：装到 /Applications
#    先用 --analyze 生成组件属性表，再关掉 BundleIsRelocatable：
#    否则机器上别处已有同 bundle id 的 SMBClientCopy.app（如 build 目录的测试副本）时，
#    Installer 会把安装目标“重定位”到那份副本，而不是 /Applications。
pkgbuild --analyze --root "${STAGE}" "${DIST}/component.plist" >/dev/null
/usr/bin/python3 - "${DIST}/component.plist" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, "rb") as f:
    arr = plistlib.load(f)
for item in arr:
    item["BundleIsRelocatable"] = False
    item["BundleIsVersionChecked"] = False
    item["BundleHasStrictIdentifier"] = True
with open(path, "wb") as f:
    plistlib.dump(arr, f)
PY
pkgbuild \
    --root "${STAGE}" \
    --component-plist "${DIST}/component.plist" \
    --identifier "com.local.${APP_NAME}.pkg" \
    --version "${VERSION}" \
    --install-location "/Applications" \
    --scripts "${SCRIPTS}" \
    "${COMPONENT}"

# 4. 欢迎页 / 结束页
cat > "${RES}/welcome.html" <<'HTML'
<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta http-equiv="Content-Type" content="text/html; charset=utf-8"></head><body style="font-family:-apple-system,'PingFang SC',sans-serif;font-size:13px;color:#222;margin:12px 16px;">
<h2 style="margin:0 0 8px;">安装 SMBClientCopy</h2>
<p>SMBClientCopy 是一个常驻菜单栏的小工具：在 Finder 里复制同一个网络共享（SMB）内的文件时，拦截 ⌘V，改由本机读取后写入，显示实时进度、可随时取消，不阻塞整卷。</p>
<p>此安装包会把 <b>SMBClientCopy.app</b> 安装到「应用程序」文件夹，并在安装完成后自动启动一次。安装过程不会改动任何系统设置。</p>
</body></html>
HTML

cat > "${RES}/conclusion.html" <<'HTML'
<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta http-equiv="Content-Type" content="text/html; charset=utf-8"></head><body style="font-family:-apple-system,'PingFang SC',sans-serif;font-size:13px;color:#222;margin:12px 16px;">
<h2 style="margin:0 0 8px;">安装完成</h2>
<p>SMBClientCopy 已装到「应用程序」，并已尝试自动启动（菜单栏会出现一个蓝底图标）。</p>
<p><b>首次使用需要授权一次（系统限制，安装包无法代替勾选）：</b></p>
<ol style="margin:4px 0 8px 18px;padding:0;">
<li>菜单栏点开 SMBClientCopy 图标，选择「打开辅助功能设置...」；</li>
<li>在「隐私与安全性 → 辅助功能」里勾选（或点 + 添加）SMBClientCopy；</li>
<li>菜单显示「状态：已就绪（⌘V 拦截运行中）」即生效。</li>
</ol>
<p>建议再到菜单里勾选「登录时自动启动」，以后登录自动常驻。完整说明见菜单「关于 SMBClientCopy… → 打开说明文档」。</p>
</body></html>
HTML

cat > "${DIST}/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>${APP_NAME}</title>
    <organization>com.local.${APP_NAME}</organization>
    <domains enable_localSystem="true"/>
    <options customize="never" require-scripts="true" hostArchitectures="arm64"/>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <choices-outline>
        <line choice="default">
            <line choice="com.local.${APP_NAME}.pkg"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="com.local.${APP_NAME}.pkg" visible="false">
        <pkg-ref id="com.local.${APP_NAME}.pkg"/>
    </choice>
    <pkg-ref id="com.local.${APP_NAME}.pkg" version="${VERSION}" onConclusion="none">${APP_NAME}-component.pkg</pkg-ref>
</installer-gui-script>
XML

# 5. 合成最终安装包
productbuild \
    --distribution "${DIST}/Distribution.xml" \
    --resources "${RES}" \
    --package-path "${DIST}" \
    "${FINAL_PKG}"

# 6. 只保留最终 pkg
rm -rf "${STAGE}" "${SCRIPTS}" "${RES}" "${COMPONENT}" "${DIST}/Distribution.xml" "${DIST}/component.plist"
echo "安装包已生成: ${FINAL_PKG}"
