# 外部资源与开源项目（CREDITS）

本项目的原创部分（见下「原创范围」）建立在以下开源软件、公开规范与社区资料之上。这里列出实际使用/参考过的外部资源及其归属；**未复制任何 GPL 源代码进本仓库**。

## 原创范围

| 文件 | 说明 | 许可 |
| --- | --- | --- |
| `src/mt7612-eject.S` | 887 字节 AArch64 裸系统调用弹光盘程序（`USBDEVFS_DISCONNECT_CLAIM` + `USBDEVFS_BULK` 发送 SCSI `START STOP UNIT` CBW）的汇编源码；与 `bin/mt7612-eject` 逐字节对应（`tools/build_elf.py` 可复现） | MIT |
| `bin/mt7612-eject` | 上述源码编译产物（887 B，SHA256 `02d48dcf…`），已在 CMIOT AX18 + Mercury UD13 上实测 | MIT |
| `scripts/21-mt7612-eject` | USB 热插拔自动弹光盘脚本 | MIT |
| `setup.sh` | 一键部署脚本 | MIT |
| `config/wireless`、`config/usb-mode.json`、`config/openwrt-extra.config` | 示例配置 / 编译配置摘录 | MIT |
| `docs/`、`README.md`、`tools/build_elf.py`、`Makefile` | 文档与构建脚本 | MIT |

> 说明：本项目是在实测/调试自己的网卡过程中写出的，协议依据是公开的 USB Mass Storage Bulk-Only 规范与 Linux usbfs ioctl 接口，没有直接拷贝 `usb_modeswitch` 或 OpenWrt `usbmode` 的代码。

## 开源项目与代码来源

| 项目 | 地址 | 许可 | 在本项目中的用途 |
| --- | --- | --- | --- |
| **Linux 内核 mt76 驱动**（含 `mt76x2u`） | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git (`drivers/net/wireless/mediatek/mt76`) | GPL-2.0（内核模块） | 提供 MT7612U USB 网卡驱动；匹配 `2c4e:0103`（Mercury UD13）等 USB ID；由固件包 `kmod-mt76x2u` 打包 |
| **ImmortalWRT / VIKINGYFY 分支** | https://github.com/VIKINGYFY/immortalwrt | GPL-2.0 | 路由器固件基础源码（Linux 6.18.55）、`ipq6018-common.dtsi` / `ipq6018-nowifi.dtsi`、`Config` 机制；本项目编译配置基于其 `CMIOT-AX18-WIFI-NO` |
| **OpenWrt `usbmode`** | https://git.openwrt.org/?p=project/usbmode.git （打包于 https://github.com/openwrt/openwrt/tree/master/package/utils/usbmode） | GPL-2.0-or-later | 通用 USB 模式切换的 JSON 配置格式（`/etc/usb-mode.json`）与 `StandardEject` 思路参考；**其二进制在本机因精简 libusb claim 失败被弃用** |
| **usb_modeswitch** | http://www.draisberghof.de/usb_modeswitch/ （GitHub 镜像：https://github.com/Danw33/usb-modeswitch） | GPL-2.0+ | 协议参考：`StandardEject` / `MessageContent`（`55 53 42 43 … 1b …` CBW 弹出虚拟光驱）；Linux 桌面用户的替代方案 |
| **OpenWrt / ImmortalWRT LuCI 无线组件** | `luci-mod-network`、`rpcd-mod-iwinfo`、`libiwinfo`、`wifi-scripts`（含 `iwinfo`） | Apache-2.0 / GPL-2.0 等（见各自包） | 固件内置的「网络 → 无线」管理页面与无线信息查询 |
| **hostapd / wpad** | https://w1.fi/hostapd/ | BSD-3-Clause | 固件内置 `wpad-openssl`，通过 nl80211 把 `phy0` 拉起为 AP（WPA2-PSK） |
| **wireless-regdb** | https://git.kernel.org/pub/scm/linux/kernel/git/sforshee/wireless-regdb.git | ISC | 国家代码 `CN` 的 5 GHz 信道/功率限制 |

## 公开规范与内核接口

- **USB Mass Storage Class Bulk-Only Transport (BOT) 1.0**：31 字节 CBW 格式（`USBC` 签名 + tag + 数据长度 + flags/LUN/CB长度 + CDB）。
- **SCSI Primary Commands (SPC)**：`START STOP UNIT`（opcode `0x1B`），`LoEj=1, Start=0` 表示弹出介质。
- **Linux usbfs ioctls**：`USBDEVFS_DISCONNECT_CLAIM`（`0x8108551B`，flags=1 仅当接口绑定指定驱动时解绑并接管）、`USBDEVFS_CLAIMINTERFACE`（`0x8004550F`）、`USBDEVFS_BULK`（`0xC0185502`）。
- **Linux AArch64 syscall ABI**：`openat(56)`、`read(63)`、`write(64)`、`ioctl(29)`、`close(57)`、`exit(93)`。

## 社区资料与实测帖子（只读参考）

| 资料 | 链接 | 参考内容 |
| --- | --- | --- |
| OpenWrt 论坛：Mediatek WiFi USB dongle that start as CDROM | https://forum.openwrt.org/t/mediatek-wifi-usb-dongle-that-start-as-cdrom/80741 | MT7612U 光盘模式启动与 `StandardEject` |
| SHUR1K-N/WiFi-Shadowapple-Resources issue #4 | https://github.com/SHUR1K-N/WiFi-Shadowapple-Resources/issues/4 | OpenWrt `usb-mode.json` 中 `0e8d:2870` 配置示例 |
| usb_modeswitch 论坛：COMFAST CF-WU782AC USB adapter linux support | https://www.draisberghof.de/usb_modeswitch/bb/viewtopic.php?t=2848 | `StandardEject=1` + `TargetProductList="7612"` 配置 |
| maurixmystic/CF-WU785AC-Batocera-41 | https://github.com/maurixmystic/CF-WU785AC-Batocera-41 | Linux(Batocera) 下 `0e8d:2870` 的 `MessageContent` 与 udev 规则；拆电阻永久关闭光盘模式 |
| OpenWrt Wiki: USB mode switch | https://openwrt.org/docs/guide-user/network/wan/wwan/usb-modeswitching | `usb-mode.json` 与 `sdparm --eject` 等切换方式 |
| Linux Wireless Wiki: zd1211rw driverless | https://wireless.wiki.kernel.org/en/users/drivers/zd1211rw/driverless | 「虚拟光驱 → eject → 重枚举」机制的早期说明 |
| 博客园：ArchLinux 如何制服国产免驱网卡 | https://www.cnblogs.com/M0x1n/articles/23294080 | `0e8d:2870` 手工 `usb_modeswitch -M` 与 udev 规则 |
| luyublog：linux 上启用 comfast 无线网卡（Debian 12） | https://luyublog.com/useComfastWirelessNetDeviceOnDebian12 | `usb_modeswitch -v 0e8d -p 2870 -R` + `modprobe mt76x2u` |
| 无忧启动论坛：如何直通 USB 无线网卡给 OpenWrt | http://wuyou.net/forum.php?mod=viewthread&tid=448382 | PVE 下同款 `0e8d:2870` 的 udev 自动切换 |
| 1261685372/ax18usb | https://github.com/1261685372/ax18usb | CMIOT AX18 硬改 USB3.0 的固件/DTS 参考（本项目未使用其代码，仅作硬件改造思路参考） |

## 固件平台与工具链

- **GitHub Actions**（`ubuntu-24.04`、`actions/cache/restore|save`）：云编译固件（外部构建平台）。
- **南京大学开源镜像站** `https://mirrors.nju.edu.cn/immortalwrt/`：刷机后 `apk` 软件源（实测比官方源快）。
- **clang**（Apple Clang 21）：本机用于把 `src/mt7612-eject.S` 交叉汇编为 AArch64 目标文件（`tools/build_elf.py`）；用户也可用 `aarch64-linux-gnu-gcc` 按 README 命令编译。
