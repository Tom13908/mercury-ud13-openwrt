# Mercury UD13 (MT7612U) on OpenWrt

让 Windows「免驱版」**水星 UD13（Mercury UD13，MT7612U）** USB 无线网卡在 OpenWrt 上自动脱离虚拟光驱、切到 Wi-Fi 模式并作为 5 GHz AP 使用的一整套最小方案：**一个 887 字节的无 libusb 弹光盘工具 + 热插拔脚本 + 一键部署脚本 + 固件编译配置 + USB 2.0/3.0 说明**。

- 验证平台：`CMIOT AX18`（IPQ6018，硬改 USB-A 口）+ `VIKINGYFY/immortalwrt`（Linux **6.18.55**，WIFI-NO 精简固件）
- 适用对象：所有 `0e8d:2870`（光盘模式）→ `2c4e:0103`（Wi-Fi 模式）的 MT7612U 免驱网卡（UD13 及同方案公模）
- 原创代码许可：MIT（外部资源见 [CREDITS.md](CREDITS.md)）

---

## 这个网卡的问题

UD13 插上后先枚举为 **USB 光驱**（`0e8d:2870`，CD-ROM `MediaTek Flash autorun 0.01`，里面是 Windows 驱动安装程序）。Windows 下驱动会自动发弹出命令切到 `2c4e:0103`，Linux/OpenWrt 下没人发这个命令，所以它永远只是个光驱。

解决思路：**向它发一条 SCSI `START STOP UNIT`（LoEj=1）弹出命令**，设备会断开并以 `2c4e:0103` 重新枚举，内核主线 `mt76x2u` 驱动自动接管生成 `phy0`，随后 `wpad`/hostapd 就能起 AP。

实测 OpenWrt 自带 `/sbin/usbmode`（`usb-modeswitch` 包，StandardEject）在这张卡上会失败：

```text
eject2 did not claim interface 0 before use
```

原因是它没有先把 `usb-storage` 从接口 0 解绑就尝试 claim。本项目的 `mt7612-eject` 直接调内核 usbfs：

1. 读 `/sys/bus/usb/devices/1-1/descriptors`，动态找 Bulk OUT 端点；
2. `ioctl(USBDEVFS_DISCONNECT_CLAIM = 0x8108551B, flags=1, driver="usb-storage")`：解绑 `usb-storage` 并接管接口 0；
3. `ioctl(USBDEVFS_CLAIMINTERFACE = 0x8004550F)`；
4. `ioctl(USBDEVFS_BULK = 0xC0185502)` 发送 31 字节 CBW：`55 53 42 43 12 34 56 78 00000000 00 00 06 1b 000000 02 00`（`1b` = START STOP UNIT，`02` = LoEj）。

全程 **不依赖 libusb / libc**，是 887 字节静态 AArch64 ELF（无 `PT_INTERP`、无 `PT_DYNAMIC`，只用裸 syscall）。

## 目录结构

```text
mercury-ud13-openwrt/
├── bin/mt7612-eject            # 887B 静态 AArch64 工具（实测版，SHA256 02d48dcf…）
├── src/mt7612-eject.S          # 对应汇编源码（注释版，与 bin 逐字节对应）
├── tools/build_elf.py          # 从 .S 还原 887B ELF（需 clang 或 aarch64 gcc 做汇编）
├── scripts/21-mt7612-eject     # /etc/hotplug.d/usb/ 热插拔脚本（检测 0e8d:2870 后延时 3s 调用工具）
├── setup.sh                    # 一键部署到路由器
├── config/
│   ├── wireless                # /etc/config/wireless 示例（5G AP: CMIOT AX18 / openwrt123）
│   ├── usb-mode.json           # /etc/usb-mode.json 参考（内置 usbmode 的 StandardEject）
│   └── openwrt-extra.config    # 固件编译所需配置摘录
├── docs/usb-2.0-and-3.0.md     # 锁死 USB2.0 与开启 USB3.0 的完整说明
├── CREDITS.md                  # 外部资源、开源项目与许可
├── LICENSE
└── README.md
```

## 快速开始（已刷好带 `kmod-mt76x2u` 的 OpenWrt）

### 方式一：一键脚本（推荐）

把本仓库上传到路由器（如 `/tmp/mercury-ud13-openwrt`），SSH 登录后执行：

```sh
cd /tmp/mercury-ud13-openwrt
sh setup.sh
```

脚本会：部署 `mt7612-eject` 与热插拔脚本 → 禁用自带 `usbmode` 服务 → 写入 5G AP 配置（已有 `/etc/config/wireless` 时默认保留，`--force` 才覆盖）→ 清理 LuCI 菜单缓存并重启 `rpcd`/`uhttpd` → 拉起 `wifi` 并打印 `iwinfo`。

> 冷启动前先把网卡插好再通电（AX18 硬改口不支持开机后热插拔新设备）。

### 方式二：手动三条命令

```sh
cp bin/mt7612-eject /usr/sbin/mt7612-eject && chmod 755 /usr/sbin/mt7612-eject
cp scripts/21-mt7612-eject /etc/hotplug.d/usb/21-mt7612-eject && chmod 755 /etc/hotplug.d/usb/21-mt7612-eject
/etc/init.d/usbmode disable 2>/dev/null
# 写入 config/wireless 到 /etc/config/wireless（按需改 SSID/密码/信道）后：
rm -f /tmp/luci-indexcache.*.json && /etc/init.d/rpcd restart && /etc/init.d/uhttpd restart && wifi
```

### 验证

```sh
lsusb                                   # 应从 0e8d:2870 变成 2c4e:0103
dmesg | grep mt76x2u                    # ASIC revision / Firmware Version
iwinfo                                  # phy0-ap0 ESSID "CMIOT AX18"、5GHz、WPA2
iw dev                                  # phy0-ap0 type AP
```

默认 AP 配置（`config/wireless`）：`radio0` 5 GHz 信道 36 / VHT80 / country CN；`default_radio0` `mode=ap`、`ssid='CMIOT AX18'`、`encryption='psk2+ccmp'`、`key='openwrt123'`、`network='lan'`。

## 固件编译集成

在 OpenWrt / ImmortalWRT `.config` 里确保有（完整摘录见 [config/openwrt-extra.config](config/openwrt-extra.config)）：

```text
CONFIG_PACKAGE_kmod-mt76x2u=y     # 驱动（自动拉起 cfg80211/mac80211/mt76x02-* 等）
CONFIG_PACKAGE_wpad-openssl=y     # hostapd，AP + WPA2
CONFIG_PACKAGE_luci-mod-network=y # LuCI「网络 -> 无线」页面
CONFIG_PACKAGE_rpcd-mod-iwinfo=y  # 无线状态 RPC
CONFIG_PACKAGE_wireless-regdb=y
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-xhci-hcd=y
```

说明：

- **不需要**把 `usb-modeswitch` 编进固件（本项目的 `mt7612-eject` 替代它；实测固件自带 `usbmode` 反而报错）。
- **不需要** `luci-app-wireless`（不存在这个包，无线页面在 `luci-mod-network` 里）。
- 若像 CMIOT AX18 一样不要板载 Wi-Fi，额外关闭 `kmod-ath11k*` / `ath11k-firmware-ipq6018` / `ipq-wifi-cmiot_ax18`。
- 固件实测内置包：`kmod-mt76x2u`、`kmod-mt76-core`、`kmod-mt76-usb`、`kmod-mt76x02-common`、`kmod-mt76x02-usb`、`kmod-mt76x2-common`、`kmod-cfg80211`、`kmod-mac80211`、`wpad-openssl`、`hostapd-common`、`wireless-regdb`、`wifi-scripts`、`libiwinfo20230701`、`rpcd-mod-iwinfo`、`luci-mod-network`、`usbutils`、`kmod-usb-storage`、`kmod-usb-xhci-hcd`。

## USB 2.0 / USB 3.0

详见 **[docs/usb-2.0-and-3.0.md](docs/usb-2.0-and-3.0.md)**，要点：

- **UD13 本身只是 USB 2.0**（`bcdUSB=0x0200`，480 Mbps High-Speed），插 USB3 口也不会变快；开启 USB3 只对 USB3 U 盘/网卡有意义。
- 本机 AX18 的硬改 USB-A 口只焊了 USB2.0 的 D+/D-（拆机确认无 3.0 线路），所以实测只在 bus 1 / `1-1` 枚举。**固件/DTS 并没有软件限速**（实测 `usb@8a00000` 启用了 `usb2-phy` + `usb3-phy`，无 `maximum-speed`，dmesg 有 `Host supports USB 3.0 SuperSpeed`）。
- 如需在软件层**锁死 USB2.0**（稳定性/抗干扰），DTS 加 `&usb3 { maximum-speed = "high-speed"; };`（未在本机实测）。
- 如需**开启 USB3.0**：硬件补焊 SuperSpeed 差分对到 USB3 Type-A 的 5 个引脚（SSRX±/SSTX±/GND_DRAIN），软件保持当前 `&ssphy_0` / `&usb3` 启用且不加限速；硬件参考可看 [1261685372/ax18usb](https://github.com/1261685372/ax18usb)。

## 已知限制与 FAQ

1. **`mt7612-eject` 写死了设备路径**：`/dev/bus/usb/001/002` 和 `/sys/bus/usb/devices/1-1/descriptors`，对应 AX18 冷启动首次枚举（bus 1 / 1-1 / devnum=2）。若运行中反复热插拔导致 devnum 变成 3、4…，或换到别的机器/端口，需要改 `src/mt7612-eject.S` 里 `s_dev`、`s_desc` 后重新编译（见 `Makefile` / `tools/build_elf.py`）。
2. **LuCI 找不到「网络 -> 无线」**：不是驱动没装好。LuCI 会缓存菜单索引，若在无线就绪前生成过 `/tmp/luci-indexcache.*.json`，菜单入口会被隐藏。执行 `rm -f /tmp/luci-indexcache.*.json && /etc/init.d/rpcd restart && /etc/init.d/uhttpd restart` 后强制刷新浏览器（`setup.sh` 已包含）。直达地址：`http://<路由器IP>/cgi-bin/luci/admin/network/wireless`。
3. **冷启动才识别、热插拔没反应**：AX18 硬改口实测不支持开机后新插设备，需插好网卡再断电冷启动；偶尔完全 `lsusb` 不显示属于接触/上电问题（重新插紧再通电）。
4. **MT7612U 不能 2.4G + 5G 同时发射**：单射频，`config/wireless` 只配置 5 GHz VHT80。
5. **固件自带 `20-usb_mode` 仍会尝试一次内置弹光盘并失败**（3 秒后由 `21-mt7612-eject` 接管）；不影响使用，想干净可把 `/etc/hotplug.d/usb/20-usb_mode` 重命名备份。
6. **硬件永久关闭虚拟光驱（未在本项目执行）**：拆掉芯片 CHIP_MODE 三个 1kΩ 上拉电阻（pin 45/46/47），让设备上电直接进 Wi-Fi 模式，不再需要任何弹光盘步骤；或 SPI NOR 编程器刷 25Qxx（可能含校准数据，勿乱擦）。软方案已稳定可用，不建议普通用户动烙铁。

## 重新编译 `mt7612-eject`

```sh
# 本仓库源码与实测 887B 二进制逐字节对应：
python3 tools/build_elf.py      # 需要 clang（会用 --target=aarch64-linux-gnu 只做汇编）
sha256sum bin/mt7612-eject      # 02d48dcfe1445edd4773b52f61a610c22307d6d989998cbc4b46997a896637a7

# 或在 Linux 上用标准交叉工具链（产物布局不同但功能等价）：
aarch64-linux-gnu-gcc -nostdlib -static -Wl,-Ttext=0x400000 -Wl,-e,_start \
    -o mt7612-eject src/mt7612-eject.S
```

## 验证状态

- **已实测（CMIOT AX18 + Mercury UD13）**：`mt7612-eject` 手动执行成功切换 `0e8d:2870 → 2c4e:0103`；`mt76x2u` 自动绑定生成 `phy0`；5G AP `CMIOT AX18` 正常广播、WPA2 加密、`iwinfo` 正常；LuCI 无线页面缓存问题已定位并修复；源码重新汇编产物与实测二进制 SHA256 一致。
- **未完成/未实测**：部署热插拔脚本后的「彻底断电冷启动全自动触发」未单独验收；DTS 的 USB2.0 锁速片段未在本机编译验证；AX18 USB3.0 补焊未执行。

## 许可与致谢

原创部分采用 MIT。外部开源项目、规范与社区资料见 [CREDITS.md](CREDITS.md)（Linux mt76、OpenWrt usbmode、usb_modeswitch、ImmortalWRT、LuCI、hostapd、wireless-regdb 等）。
