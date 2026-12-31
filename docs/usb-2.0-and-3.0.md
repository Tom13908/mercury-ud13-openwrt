# USB 2.0 锁定与 USB 3.0 开启说明（CMIOT AX18 / Mercury UD13）

本文区分 **实测** 与 **推断/未实测**，避免把推测当结论。

## 0. 先给结论

| 对象 | 事实 | 依据 |
| --- | --- | --- |
| Mercury UD13 网卡 | **仅 USB 2.0 High-Speed（480 Mbps）**，`bcdUSB=0x0200`，`bcdDevice=0x0001` | 实测：Mac 端 `ioreg` 描述符；路由器 dmesg `new high-speed USB device` |
| 光盘模式 | `0e8d:2870`（`CD-ROM MediaTek Flash autorun 0.01`） | 实测 |
| Wi-Fi 模式 | `2c4e:0103`（`802.11ac WLAN`，Mercury UD13） | 实测 |
| AX18 SoC USB 控制器 | `soc@0/usb@8a00000`，`compatible = "qcom,ipq6018-dwc3", "qcom,snps-dwc3"`，`dr_mode = "host"`，`phy-names = "usb2-phy", "usb3-phy"`，`status = "okay"`，**无 `maximum-speed` 限制** | 实测：路由器 `/proc/device-tree` |
| AX18 固件 USB 栈 | 启动时同时注册 USB2 总线（bus 1）和 USB3 总线（bus 2），dmesg 有 `Host supports USB 3.0 SuperSpeed` | 实测：`dmesg` |
| 本机硬改口 | 只焊了 USB 2.0 的 D+/D- 等线（拆机确认没有 SuperSpeed 线路），所以 UD13 只在 **bus 1 / 端口 1-1** 枚举 | 实测（拆机 + dmesg） |

**一句话**：UD13 自己就是 USB 2.0 网卡；AX18 的 SoC 和固件本身是支持 USB 3.0 的，只是本机硬改没接 3.0 线。所以当前「只跑 USB 2.0」是**硬件走线决定的**，软件上并没有锁速。

---

## 1. 为什么 UD13 永远只会跑 USB 2.0

- 网卡的 USB 设备描述符里 `bcdUSB = 0x0200`（USB 2.0），只实现了 High-Speed（480 Mbps）信号。
- 即使插到 USB 3.0 口，USB 3.0 口也兼容 USB 2.0：它会在同一 xHCI 控制器的 USB2 根集线器上枚举（本机即 `usb 1-1`，`480 Mbps`）。
- `mt76x2u` 驱动与 USB 速率无关；但 802.11ac 2x2 5GHz VHT80 实际吞吐远低于 480 Mbps（社区实测约 150–270 Mbps），USB 2.0 不是瓶颈。

---

## 2. 如果要在固件里「锁死 USB 2.0」（稳定性选项）

适用场景：硬改走线较长、USB3 差分对接触不良导致链路反复训练/掉设备，或者想减少 USB3 对 2.4 GHz 的干扰；以及**本机现状是硬件只有 2.0，若想让软件层也明确禁止探测 SuperSpeed**。

### 方法 A：DTS 加 `maximum-speed`

在板级 DTS 或 `target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6018-nowifi.dtsi` 里（`#include "ipq6018.dtsi"` 之后）加入：

```dts
&usb3 {
	maximum-speed = "high-speed";
};
```

- 节点关系：本机固件（内核 6.18.55）实测 `/proc/device-tree/soc@0/usb@8a00000` 是**单节点**（`compatible = "qcom,ipq6018-dwc3", "qcom,snps-dwc3"`，没有独立的 `dwc3@8a00000` 子节点），所以属性加在 `&usb3` 上。
- 如果你的内核/分支把 wrapper 与 `snps,dwc3` 拆成父子节点，则把属性写在 `snps,dwc3` 子节点上（`maximum-speed` 是 dwc3 core 解析的属性）。
- 需要在编译固件时重新生成 DTB 并刷入生效，**无法在运行时通过 sysfs/模块参数修改**（推断，基于 dwc3 机制）。

### 方法 B：直接关掉 USB3 PHY（推断，未实测）

```dts
&ssphy_0 {
	status = "disabled";
};
```

这样控制器只用 `usb2-phy`。效果与方法 A 类似，但不同内核版本对缺失 PHY 的处理可能不同，优先用方法 A。

> **实测状态**：以上两种 DTS 改法**未在本机验证**（本机硬件只接了 USB2 线，不改 DTS 也只会枚举 USB2；实测当前 DTS 里没有 `maximum-speed`）。
> 验证方法：重新编译刷入后 `dmesg | grep -E "SuperSpeed|usb 1-1"` 应只看到 bus 1（USB2），不再出现 `Host supports USB 3.0 SuperSpeed`。

---

## 3. 如何在 AX18 上开启 USB 3.0

### 3.1 软件层（当前固件已满足，无需改动）

实测 `VIKINGYFY/immortalwrt` 的 `ipq6018-common.dtsi` 已经启用全部 USB3 相关节点：

```dts
&qusb_phy_0 { status = "okay"; };   /* USB2 PHY */
&ssphy_0    { status = "okay"; };   /* USB3 SuperSpeed PHY */
&usb3       { dr_mode = "host"; status = "okay"; };
```

路由器实测 dmesg 也确认了：

```text
xhci-hcd xhci-hcd.1.auto: new USB bus registered, assigned bus number 1   # USB2
xhci-hcd xhci-hcd.1.auto: new USB bus registered, assigned bus number 2   # USB3
xhci-hcd xhci-hcd.1.auto: Host supports USB 3.0 SuperSpeed
```

所以**只需保证**：
1. 不要把 `&ssphy_0` 禁掉、不要加 `maximum-speed = "high-speed"` 限制；
2. 内核包含 `kmod-usb-xhci-hcd`（本固件已内置）以及 `usb3-phy` 对应驱动（已在固件中）。

### 3.2 硬件层（本机没做，需要补焊）

本机硬改 USB-A 母座只接了 USB 2.0 的 4 根线（VBUS / D- / D+ / GND）。要用 USB 3.0 SuperSpeed，需要把 SoC 侧 USB3 PHY 的 SuperSpeed 差分对补焊到 USB 3.0 Type-A 母座对应的 5 个引脚：

| USB 3.0 Type-A 引脚 | 信号 | 是否需要补焊（相对本机现状） |
| --- | --- | --- |
| 1 | VBUS（+5V） | 已有（注意 USB3 规范要求 ≥900 mA 供电能力） |
| 2 | D− | 已有 |
| 3 | D+ | 已有 |
| 4 | GND | 已有 |
| 5 | StdA_SSRX− | **需补焊**（接 SoC USB3 RX−） |
| 6 | StdA_SSRX+ | **需补焊**（接 SoC USB3 RX+） |
| 7 | GND_DRAIN | **需补焊**（就近接地） |
| 8 | StdA_SSTX− | **需补焊**（接 SoC USB3 TX−） |
| 9 | StdA_SSTX+ | **需补焊**（接 SoC USB3 TX+） |

注意点（推断/通用工程经验）：
- SuperSpeed 差分对是高速信号，走线要尽量等长、短、少过孔，且 RX/TX 不要接反；具体焊点/测试点位置需对照 AX18 主板点位图或用万用表沿 `usb@8a00000` 的 PHY 走线查找；
- 可参考开源硬改项目 **[1261685372/ax18usb](https://github.com/1261685372/ax18usb)**（已硬改 USB3.0 的 AX18 固件/DTS 说明；它基于较老的 lean 4.4 内核，不能直接套用到 6.18 固件，但可参考硬件改造思路与图片）。

### 3.3 验证 USB 3.0 是否生效

```sh
dmesg | grep -i SuperSpeed        # 应出现 Host supports USB 3.0 SuperSpeed
lsusb -t                           # USB3 设备应挂在 Bus 002、速率 5000M
```

### 3.4 重要提醒

**UD13 本体只有 USB 2.0**：即使把 AX18 的 USB3 线路全部补齐并开启，插 UD13 也还是 480 Mbps（`usb 1-1`），不会提升无线速率。开启 USB3.0 只对插 **USB3 U 盘 / USB3 网卡 / USB3 Hub** 有意义。如果这台 AX18 只打算带 UD13，**保持现状（只走 USB2.0）反而更稳**，也是本项目实际采用的方式。

---

## 4. 对 `mt7612-eject` 路径的影响

当前 `src/mt7612-eject.S` 里写死：

```text
/dev/bus/usb/001/002
/sys/bus/usb/devices/1-1/descriptors
```

- 对 UD13 这种 USB2 设备：无论插在 USB2 口还是 USB3 物理口，它都枚举在 USB2 总线上；在 AX18 上就是 bus 1 / `1-1`（冷启动首次枚举 devnum=2 时可用）。
- 如果同一条 USB2 总线上先枚举了别的设备（devnum ≠ 2），或者换到其他机器（bus 号/端口不同），就需要修改源码里 `s_dev`、`s_desc` 两行后重新编译。
- 如果你真的在 AX18 上补焊了 USB3 并插入 **USB3 设备**，它会出现在 USB3 总线（bus 2、端口 `2-1` 之类）；本工具默认为 USB2 的 `0e8d:2870` 设计，不针对 USB3 设备（协议原理相同，改路径即可，但需自行验证）。
