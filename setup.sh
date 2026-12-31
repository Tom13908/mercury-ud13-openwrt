#!/bin/sh
# 在 OpenWrt 路由器上部署 Mercury UD13（MT7612U）自动弹光盘 + 5G AP 配置
# 用法（把本仓库目录上传到路由器 /tmp 后）：
#   sh setup.sh            # 保留已有 /etc/config/wireless
#   sh setup.sh --force    # 强制覆盖为默认 AP 配置（SSID: CMIOT AX18 / 密码: openwrt123）
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[1/5] 部署 mt7612-eject 与热插拔脚本..."
cp "$DIR/bin/mt7612-eject" /usr/sbin/mt7612-eject
chmod 755 /usr/sbin/mt7612-eject
mkdir -p /etc/hotplug.d/usb
cp "$DIR/scripts/21-mt7612-eject" /etc/hotplug.d/usb/21-mt7612-eject
chmod 755 /etc/hotplug.d/usb/21-mt7612-eject

echo "[2/5] 关闭自带 usbmode 服务（实测对 0e8d:2870 报 eject2 did not claim interface 0）..."
/etc/init.d/usbmode stop 2>/dev/null || true
/etc/init.d/usbmode disable 2>/dev/null || true

echo "[3/5] 写入无线 AP 配置..."
if [ -f /etc/config/wireless ] && [ "$1" != "--force" ]; then
    echo "      已存在 /etc/config/wireless，保留现有配置（如需覆盖请加 --force）"
else
    [ -f /etc/config/wireless ] && cp /etc/config/wireless /etc/config/wireless.bak-mt7612
    cp "$DIR/config/wireless" /etc/config/wireless
fi

echo "[4/5] 清理 LuCI 菜单缓存并重启 Web 服务（否则可能不显示「网络 -> 无线」）..."
rm -f /tmp/luci-indexcache.*.json
/etc/init.d/rpcd restart 2>/dev/null || true
/etc/init.d/uhttpd restart 2>/dev/null || true

echo "[5/5] 拉起无线..."
if [ ! -e /sys/bus/usb/devices/1-1/idVendor ] || [ "$(cat /sys/bus/usb/devices/1-1/idVendor 2>/dev/null)" != "0e8d" ]; then
    wifi || true
else
    echo "      检测到 USB 网卡当前仍为光盘模式 0e8d:2870，执行切换..."
    /usr/sbin/mt7612-eject || true
    sleep 5
    wifi || true
fi

sleep 2
iwinfo 2>/dev/null || true
echo "完成。默认 SSID: CMIOT AX18  密码: openwrt123"
