/*
 * mt7612-eject.S — 让处于 Windows 免驱光盘模式（0e8d:2870）的
 *                  Mercury UD13（MT7612U）弹出虚拟 CD-ROM、切换到
 *                  Wi-Fi 模式（2c4e:0103）的极小 AArch64 裸系统调用工具。
 *
 * 特点：
 *   - 不依赖 libusb / libc，静态 ELF（无 PT_INTERP、无 PT_DYNAMIC）
 *   - 直接使用 Linux usbfs 内核接口：
 *       1) 读 /sys/bus/usb/devices/1-1/descriptors，找出 Bulk OUT 端点
 *       2) USBDEVFS_DISCONNECT_CLAIM(interface 0, flags=1, "usb-storage")
 *          把 usb-storage 从接口 0 解绑并接管（自带 usbmode 失败的那一步）
 *       3) USBDEVFS_CLAIMINTERFACE(interface 0)
 *       4) USBDEVFS_BULK 发送 31 字节 CBW：
 *          55 53 42 43 12 34 56 78 00000000 00 00 06
 *          1b 000000 02 00   ← SCSI START STOP UNIT，LoEj=1 (弹出介质)
 *   - 目标设备 len(chip)=AArch64 / OpenWrt (musl 或纯内核, 无用户态库)
 *
 * 编译（交叉工具链）：
 *   aarch64-linux-gnu-gcc -nostdlib -static -Wl,-Ttext=0x400000 -Wl,-e,_start \
 *       -o mt7612-eject mt7612-eject.S
 * 或生成与原版字节一致的 887 字节 ELF（见 tools/build_elf.py）。
 *
 * 注意：设备节点 /dev/bus/usb/001/002 与 sysfs 路径 1-1 是按
 * CMIOT AX18 的 USB2 口（bus 1, port 1-1, 冷启动首次枚举 devnum=2）写死的；
 * 换端口/换机器需要按实际 sysfs 的 busnum/devnum 修改下面两个字符串。
 */

	.section .text
	.global _start

_start:
	/* fd = openat(AT_FDCWD, "/dev/bus/usb/001/002", O_RDWR) */
	mov	x0, #-100
	adr	x1, s_dev
	mov	x2, #2
	mov	x3, #0
	mov	x8, #56			// __NR_openat
	svc	#0
	cmp	x0, #0
	b.lt	fail_open

	mov	x19, x0			// x19 = usbfs fd
	sub	sp, sp, #0x1000		// 4 KiB 栈缓冲（descriptors + ioctl 结构）

	mov	w24, #1			// 默认 Bulk OUT 端点号 = 1

	/* dfd = openat(AT_FDCWD, descriptors path, O_RDONLY) */
	mov	x0, #-100
	adr	x1, s_desc
	mov	x2, #0
	mov	x3, #0
	mov	x8, #56			// __NR_openat
	svc	#0
	cmp	x0, #0
	b.lt	parse_done		// 打不开就沿用默认端点 1

	mov	x22, x0			// x22 = descriptors fd
	mov	x0, x22
	mov	x1, sp
	mov	x2, #0x400		// 最多读 1024 字节
	mov	x8, #63			// __NR_read
	svc	#0
	cmp	x0, #0
	b.le	close_desc
	mov	x23, x0			// x23 = 读取长度
	mov	x9, #0			// x9 = 当前描述符偏移

parse_loop:
	cmp	x9, x23
	b.ge	close_desc
	ldrb	w10, [sp, x9]		// w10 = bLength
	cmp	w10, #3
	b.lt	close_desc
	add	x12, x9, #1
	ldrb	w11, [sp, x12]		// bDescriptorType
	cmp	w11, #5			// 5 = ENDPOINT
	b.ne	next_desc

	add	x12, x9, #2
	ldrb	w12, [sp, x12]		// bEndpointAddress
	add	x13, x9, #3
	ldrb	w13, [sp, x13]		// bmAttributes
	and	w13, w13, #3
	cmp	w13, #2			// 2 = BULK
	b.ne	next_desc
	tbz	w12, #7, found_ep	// bit7==0 => OUT 端点

next_desc:
	uxtb	w10, w10
	add	x9, x9, x10
	b	parse_loop

found_ep:
	mov	w24, w12		// 记下动态找到的 Bulk OUT 端点号

close_desc:
	mov	x0, x22
	mov	x8, #57			// __NR_close
	svc	#0

parse_done:
	/* 构造 struct usbdevfs_disconnect_claim：interface=0, flags=1, driver="usb-storage" */
	mov	x9, #0x800
	add	x9, sp, x9
	str	wzr, [x9]		// interface = 0
	mov	w1, #1			// USBDEVFS_DISCONNECT_CLAIM_IF_DRIVER
	str	w1, [x9, #4]		// flags = 1
	adr	x1, s_driver
	mov	w2, #0xb		// 复制 11 字节 "usb-storage"
	add	x3, x9, #8
copy_driver:
	ldrb	w4, [x1], #1
	strb	w4, [x3], #1
	subs	w2, w2, #1
	b.ne	copy_driver

	/* ioctl(fd, USBDEVFS_DISCONNECT_CLAIM, &claim)  (0x8108551B) */
	mov	x0, x19
	mov	x1, #0x551b
	movk	x1, #0x8108, lsl #16
	mov	x2, x9
	mov	x8, #29			// __NR_ioctl
	svc	#0
	mov	x20, x0
	adr	x1, s_dc
	bl	print_str
	mov	x0, x20
	bl	print_num

	/* ioctl(fd, USBDEVFS_CLAIMINTERFACE, &iface=0)  (0x8004550F) */
	mov	x9, #0x800
	add	x9, sp, x9
	str	wzr, [x9]
	mov	x0, x19
	mov	x1, #0x550f
	movk	x1, #0x8004, lsl #16
	mov	x2, x9
	mov	x8, #29			// __NR_ioctl
	svc	#0
	mov	x20, x0
	adr	x1, s_claim
	bl	print_str
	mov	x0, x20
	bl	print_num

	/* ioctl(fd, USBDEVFS_BULK, &{ep=w24, len=31, timeout=2000, data=s_cbw}) (0xC0185502) */
	mov	x9, #0x840
	add	x9, sp, x9
	str	w24, [x9]		// ep
	mov	w1, #0x1f		// len = 31
	str	w1, [x9, #4]
	mov	w1, #0x7d0		// timeout = 2000 ms
	str	w1, [x9, #8]
	adr	x2, s_cbw
	str	x2, [x9, #0x10]		// data 指针
	mov	x0, x19
	mov	x1, #0x5502
	movk	x1, #0xc018, lsl #16
	mov	x2, x9
	mov	x8, #29			// __NR_ioctl
	svc	#0
	mov	x20, x0
	adr	x1, s_bulk
	bl	print_str
	mov	x0, x20
	bl	print_num

	/* close(fd) */
	mov	x0, x19
	mov	x8, #57			// __NR_close
	svc	#0

exit0:
	mov	x0, #0
	mov	x8, #93			// __NR_exit
	svc	#0

fail_open:
	neg	x0, x0
	bl	print_num
	b	exit0

/* void print_str(const char *s)：write(2, s, strlen(s)) */
print_str:
	mov	x0, x1
	mov	x2, #0
strlen_loop:
	ldrb	w3, [x0, x2]
	cbz	w3, do_write
	add	x2, x2, #1
	b	strlen_loop
do_write:
	mov	x1, x0
	mov	x0, #2			// stderr
	mov	x8, #64			// __NR_write
	svc	#0
	ret

/* void print_num(long v)：十进制打印（含负号）到 stderr */
print_num:
	sub	sp, sp, #0x40
	add	x1, sp, #0x3f		// 从缓冲区末尾往前写
	mov	x2, x1
	strb	wzr, [x2]		// 结尾 NUL
	mov	x3, x2
	cmp	x0, #0
	b.ge	positive
	neg	x0, x0
	mov	x4, #1			// 负数标记
	b	div_loop_start
positive:
	mov	x4, #0
div_loop_start:
div_loop:
	mov	x5, #0xa
	udiv	x6, x0, x5
	msub	x7, x6, x5, x0		// x7 = x0 % 10
	add	w7, w7, #0x30
	sub	x3, x3, #1
	strb	w7, [x3]
	mov	x0, x6
	cbnz	x0, div_loop
	cbz	x4, emit
	sub	x3, x3, #1
	mov	w7, #0x2d		// '-'
	strb	w7, [x3]
emit:
	sub	x2, x2, x3		// len = end - start
	mov	x1, x3
	mov	x0, #2
	mov	x8, #64			// __NR_write
	svc	#0
	add	sp, sp, #0x40
	ret

/* ---- 只读数据（全部内联在 .text 中，避免任何重定位） ---- */
s_dev:
	.asciz	"/dev/bus/usb/001/002"
s_desc:
	.asciz	"/sys/bus/usb/devices/1-1/descriptors"
s_driver:
	.asciz	"usb-storage"
s_dc:
	.asciz	"dc="
s_claim:
	.asciz	" claim="
s_bulk:
	.asciz	" bulk="
	.byte	0, 0, 0
	.word	0xd503201f		// nop（对齐填充，保持原版布局）
s_cbw:
	/* USB Mass Storage Bulk-Only CBW：SCSI START STOP UNIT (0x1b), LoEj=1 */
	.byte	0x55, 0x53, 0x42, 0x43	// dCBWSignature "USBC"
	.byte	0x12, 0x34, 0x56, 0x78	// dCBWTag
	.byte	0x00, 0x00, 0x00, 0x00	// dCBWDataTransferLength = 0
	.byte	0x00			// bmCBWFlags = 0 (host->device)
	.byte	0x00			// bCBWLUN = 0
	.byte	0x06			// bCBWCBLength = 6
	.byte	0x1b, 0x00, 0x00, 0x00, 0x02, 0x00	// START STOP UNIT, LoEj=1
	.byte	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
