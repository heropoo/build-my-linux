# build-my-linux — 从源码构建属于自己的 Linux 系统

> 目标：在 Arch Linux 宿主机上，完全用源代码编译出一套可独立启动的 x86_64 Linux 系统，先在 QEMU 中跑通，
> 再视情况写入 U 盘/真实硬件。路线以 **LFS 13.1 (systemd)** 为主线，辅以自写脚本与快照做可复现管理。

## 0. 进度

- [x] 0.1 目录骨架：`scripts/ notes/ sources/ logs/ snapshots/ images/`
- [x] 0.2 宿主自检：`bash scripts/00-check-host.sh` 全部通过（gcc 16.2.1 高于测试值的警告已知悉）
- [x] 0.3 源码下载 + md5 校验：94/94 全部通过（`sources/` 共 629 MB，日志 `logs/md5-check.log`）
- [x] 0.4 环境探测（`scripts/00-probe-root.sh`）：真 root、ext4 根、CapEff 全满；`chroot`/`mount tmpfs`/`mount --bind`/`mknod` 全 OK，`/dev/kvm` 存在；仅 `modprobe loop` FAIL（已改用目录模式，不需要 loop）
- [x] 0.5 目标根准备：`sudo bash scripts/02-setup-lfs.sh` —— `/mnt/lfs` 目录骨架 + 100 个源码文件 + `lfs` 用户 + `.bashrc` 已完成（2026-12-26 19:00）
- [x] 0.6 验证：`/mnt/lfs` 下 bin/lib/sbin 符号链接、usr/lib64/tools/boot/sources、`id lfs` 均正常；sources 已 synced 100 个文件
- [ ] 0.7（挪到阶段 5）可启动镜像在编译完成后用 `mkfs.ext4 -d /mnt/lfs` + `mkfs.vfat`/`mcopy` 文件方式生成，QEMU 先用 `-kernel` 直接启动

### 阶段 1（第 5 章 临时工具链）

脚本 `scripts/10-ch05.sh` 已写好（命令对照 LFS 13.1 第 5.2~5.6 原文；root 调用后自动降权 lfs 执行）：

```bash
sudo bash scripts/10-ch05.sh              # 全流程；已完成的步骤按 logs/.stamps 跳过
sudo bash scripts/10-ch05.sh glibc        # 只跑某一步（binutils-pass1|gcc-pass1|linux-headers|glibc|libstdcxx）
FORCE=1 sudo -E bash scripts/10-ch05.sh glibc   # 强制重跑
```

- 每步日志：`logs/ch05-<step>.log`；glibc 之后自动执行 5.5.3 六项工具链自检，不过就停。
- [x] 1.1 binutils-pass1
- [x] 1.2 gcc-pass1
- [x] 1.3 linux-headers
- [x] 1.4 glibc + 自检
- [x] 1.5 libstdcxx
  - 2026-12-26 19:03~19:09 全部完成，用时约 6 分钟：`x86_64-lfs-linux-gnu-gcc (GCC) 16.2.0`、`GNU ld 2.47`、`/mnt/lfs/usr/lib/libc.so.6` 与 `lib64/ld-linux-x86-64.so.2` 就位，5.5.3 六项自检全过。

### 阶段 2（第 6 章 交叉编译临时工具）

脚本 `scripts/20-ch06.sh`（命令对照 LFS 13.1 第 6.2~6.18 原文，root 调用后自动降权 lfs）：

```bash
sudo bash scripts/20-ch06.sh                 # 全部 17 步；已完成的按 logs/.stamps 跳过
sudo bash scripts/20-ch06.sh gcc-pass2       # 只跑某步（m4|ncurses|bash|coreutils|diffutils|file|findutils|gawk|grep|gzip|make|patch|sed|tar|xz|binutils-pass2|gcc-pass2）
FORCE=1 sudo -E bash scripts/20-ch06.sh xz   # 强制重跑
```

- 目标：把 m4/ncurses/bash/coreutils/... 这些工具以 `--host=$LFS_TGT`、`DESTDIR=$LFS` 方式装进 `$LFS/usr`，最后 binutils-pass2 + gcc-pass2 得到目标系统自己的 gcc/ld，`/usr/bin/cc -> gcc`。
- 每步日志：`logs/ch06-<step>.log`；仍以 lfs 用户运行、不进入 chroot。
- [x] 2.1 m4（并写 `$LFS/usr/share/config.site`）
- [x] 2.2 ncurses（含先给宿主编 `$LFS/tools/bin/tic`）
- [x] 2.3 bash（`$LFS/bin/sh -> bash`）
- [x] 2.4 coreutils（含把 chroot 移到 /usr/sbin）
- [x] 2.5 diffutils  2.6 file  2.7 findutils  2.8 gawk  2.9 grep  2.10 gzip
- [x] 2.11 make  2.12 patch  2.13 sed  2.14 tar  2.15 xz
- [x] 2.16 binutils-pass2  2.17 gcc-pass2
  - 2026-12-26 19:12~19:22 全部完成（约 10 分钟）：`/usr/bin/{gcc,cc->gcc,ld,bash,sh->bash,make,sed,tar,xz,grep,gawk,m4,patch,file,find}` 就位，`/usr/lib/libncurses.so -> libncursesw.so`。

### 阶段 3（第 7 章 进入 chroot 并构建其余临时工具）

相关脚本：`scripts/30-ch07.sh`（主流程）、`scripts/lib-chroot.sh`（挂载/卸载/chroot_run 共用函数）、
`scripts/39-enter-chroot.sh`（手动进 chroot）、`scripts/39-umount-chroot.sh`（手动卸载虚拟文件系统）。

```bash
sudo bash scripts/30-ch07.sh              # 全流程：改属主→挂载→chroot 内构建→卸载→打快照
sudo bash scripts/30-ch07.sh python       # 只跑某步（dirs|files|gettext|bison|perl|zlib|mpdecimal|python|texinfo|util-linux|cleanup）
FORCE=1 sudo -E bash scripts/30-ch07.sh zlib
SKIP_BACKUP=1 sudo -E bash scripts/30-ch07.sh   # 跳过 7.15.2 的 tar.xz 快照
sudo bash scripts/39-enter-chroot.sh      # 需要时手动进 chroot 排查
```

- 7.2 `chown --from lfs -R root:root $LFS/{usr,var,etc,tools}` + `lib64`；7.3 用 `lib-chroot.sh` 挂 `/dev /dev/pts /proc /sys /run /dev/shm`（幂等）；7.4 用书上的 `env -i` 环境 `chroot`。
- chroot 内依次：`dirs` → `files`（/etc/hosts、passwd、group、tester 用户、/var/log 文件）→ `gettext 1.0`（只拷 msgfmt/msgmerge/xgettext）→ `bison 3.8.2` → `perl 5.44.0` → `zlib 1.3.2` → `mpdecimal 4.0.1` → `python 3.14.7` → `texinfo 7.3` → `util-linux 2.42.2` → `cleanup`（删 info/man/doc、删 *.la、`rm -rf /tools`）。
- 宿主机收尾：卸载虚拟文件系统 → 备份 `snapshots/lfs-temp-tools-13.1-systemd.tar.xz`（xz 多线程）。
- [x] 3.1 改属主 + 挂载 + 进入 chroot（dirs/files）
- [x] 3.2 gettext / bison / perl / zlib / mpdecimal
- [x] 3.3 python / texinfo / util-linux
- [x] 3.4 清理 /tools + 快照备份 —— 2026-12-26 19:32 完成，快照 `snapshots/lfs-temp-tools-13.1-systemd.tar.xz`（1.2 GB）

### 阶段 4（第 8 章 构建基础系统软件，80 个包）

脚本 `scripts/40-ch08.sh`（2772 行，由脚本从 LFS 13.1 第 8 章逐页抽取命令生成，参数未改）：

```bash
sudo bash scripts/40-ch08.sh                    # 80 个包 + cleanup（约 40~90 分钟）
sudo bash scripts/40-ch08.sh glibc              # 只跑某步（步骤名见 ALL_STEPS）
FORCE=1 sudo -E bash scripts/40-ch08.sh zlib    # 强制重跑某步
SNAPSHOT=1 sudo -E bash scripts/40-ch08.sh      # 结束后宿主机打快照 snapshots/lfs-ch08-basic-system-13.1.tar.xz
sudo bash scripts/40-ch08.sh stripping cleanup  # 可选：剥离调试符号（8.84，书标注 optional，建议先备份）
```

- 执行方式同阶段 3：宿主机 root 挂虚拟文件系统 → `chroot_run /scripts/40-ch08.sh`；每步 `logs/ch08-<step>.log`，stamp 在 `/mnt/lfs/logs/.stamps/ch08-<step>.done`。
- 顺序严格按书：man-pages → iana-etc → glibc → zlib → bzip2 → xz → lz4 → zstd → file → readline → pcre2 → m4 → bc → flex → tcl → expect → dejagnu → ninja → pkgconf → binutils → gmp → mpfr → mpc → attr → acl → libcap → libxcrypt → shadow → gawk → gcc → ncurses → sed → psmisc → gettext → bison → grep → bash → libtool → gdbm → gperf → expat → inetutils → less → perl → autoconf → automake → openssl → libelf → libffi → sqlite → mpdecimal → python → flit-core → packaging → wheel → setuptools → meson → kmod → coreutils → diffutils → findutils → groff → grub → gzip → iproute2 → kbd → libpipeline → make → patch → tar → texinfo → vim → markupsafe → jinja2 → systemd → dbus → man-db → procps-ng → util-linux → e2fsprogs → cleanup。
- 跳过的块：所有测试套件（make check/test、ninja test、su tester 等，约 95 块）与交互/条件块（shadow 的 `passwd root` 改为 `echo root:root | chpasswd`；gcc 的 `ABI=32` 备注、glibc 升级路径块、glibc 可选全量 locale、tzselect、`<xxx>` localtime、ncurses LSB 可选重建、vim `:options`、systemd 的 `unshare -m ninja test`（保留 `os-release`））；groff 的 `<paper_size>` 固定为 `A4`；grub 构建 BIOS + x86_64-EFI（跳过 32 位 UEFI）；gcc config 里 include 的 chown 加存在性判断；texinfo 重建 dir 的循环加 `|| true`。
- 注意：shadow 步骤把 root 密码设为 `root`（后续应修改）；`/etc/localtime` 时区留到阶段 5（第 9 章）设置。
- [ ] 4.1 基础库/工具链（man-pages ~ bash）
- [ ] 4.2 开发工具与 Python 生态（libtool ~ jinja2）
- [ ] 4.3 systemd / dbus / 收尾包（systemd ~ e2fsprogs）
- [ ] 4.4 cleanup（`stripping` 可选）

## 1. 路线选择

| 路线 | 内容 | 适合 | 结论 |
|---|---|---|---|
| A. LFS 13.1-systemd | 按《Linux From Scratch》第 5~11 章，约 90 个包全部从源码编译 | 系统化理解 + 得到可日常使用的系统 | **主线** |
| B. 最小手搓系统 | 内核 + BusyBox/自写 init + 若干个自编工具，initramfs 直接启动 | 最快看到“自己的系统”跑起来 | 可选加餐，穿插在阶段 5 之后 |
| C. BLFS 扩展 | 在 A 之上加桌面、SSH、包管理器、浏览器等 | 长期演进 | 阶段 7 |

- LFS 13.1 发布于 2026-09-01：binutils 2.47、gcc 16.2.0、glibc 2.44、内核 7.1.8。
- System V 版 LFS 已停止更新（停在 12.4），因此 13.x 只有 systemd 版，直接用 systemd。
- 不要用“最新开发版”的包版本，严格按书上的版本号 + 补丁执行。

## 2. 宿主机体检（2026-12-26）

| 项目 | 现状 | 判断 |
|---|---|---|
| 发行版 | Arch Linux（滚动最新） | ✅ 满足 LFS 宿主需求 |
| 工具链 | gcc 16.2.1 / binutils 2.47 / glibc 2.44 / make 4.4.1 | ⚠️ 与 LFS 13.1 同代，但书上只测过 gcc ≤ 16.2.0、binutils ≤ 2.47；16.2.1 属未测试，pass1 若失败再降级 gcc 或改用最新开发版书 |
| 磁盘 | 剩余约 99 GB（/home） | ✅ 够用；目标盘镜像 40 GB（稀疏） |
| CPU / 内存 | 16 核 / 46 GB | ✅ 全量构建机时约 2~4 小时 |
| 阶段 0 依赖 | 原缺的 `bc` `mtools` `dosfstools` 已装齐；`qemu-base/qemu-desktop`、`edk2-ovmf`、`xorriso+libisoburn`、`grub`、`parted`、`e2fsprogs` 均在 | ✅ `scripts/00-check-host.sh` 全部通过 |

## 2.5 源码下载

- 书（LFS 13.1-systemd）：<https://www.linuxfromscratch.org/lfs/view/13.1-systemd/>
- 全套源码清单（99 条 URL，含补丁）：<https://www.linuxfromscratch.org/lfs/view/13.1-systemd/wget-list>
- 校验和：<https://www.linuxfromscratch.org/lfs/view/13.1-systemd/md5sums>
- 内核（书指定 7.1.8）：
  - <https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.1.8.tar.xz>
  - 清华镜像 <https://mirrors.tuna.tsinghua.edu.cn/kernel/v7.x/linux-7.1.8.tar.xz>
  - 阿里云镜像 <https://mirrors.aliyun.com/linux-kernel/v7.x/linux-7.1.8.tar.xz>
  - 目录浏览 <https://mirrors.edge.kernel.org/pub/linux/kernel/v7.x/>（sha256sums.asc 同目录）

下载到 `sources/` 并校验：

```bash
mkdir -p sources && cd sources
curl -LO https://www.linuxfromscratch.org/lfs/view/13.1-systemd/wget-list
curl -LO https://www.linuxfromscratch.org/lfs/view/13.1-systemd/md5sums
wget --input-file=wget-list --continue --no-verbose
md5sum -c md5sums
```

## 3. 目录布局（本仓库）

```
build-my-linux/
├── PLAN.md            # 本计划
├── notes/             # 每阶段的笔记、踩坑记录
├── scripts/           # 各阶段构建脚本（幂等、可重跑）
├── sources/           # 所有源码包与补丁（按书上的 wget-list + md5sums 校验）
├── logs/              # 每个包的编译日志
├── snapshots/         # 阶段检查点的 tar 快照（tools / chroot）
└── images/            # lfs.img（40G 稀疏镜像，含 EFI 分区 + ext4 根分区）
```

约定：

- 目标系统挂载点 `$LFS=/mnt/lfs`；构建一律在 `lfs` 用户下、chroot 内进行。
- 内核与 `$LFS` 内路径分开管理，禁止在宿主上直接执行目标系统的命令（避免 ld.so 冲突）。
- 所有下载走 `sources/` 本地目录，编译包用 `tar -xf` 原地解压到 `$LFS/build` 外的独立 build 目录。

## 4. 分阶段计划

| 阶段 | 对应 LFS 章节 | 主要工作 | 产出 / 检查点 | 预计（业余） |
|---|---|---|---|---|
| **0 准备** | 第 1~4 章 | 装 `mtools dosfstools edk2-ovmf`；建 40G 稀疏盘 `lfs.img` + GPT（p1 1G EFI vfat，p2 剩余 ext4）；建 `lfs` 用户、`$LFS` 目录树、环境变量；下载全部源码并校验 md5 | `sources/` 校验全绿；`df -h` 挂载正常；`scripts/00-env.sh` 可 source | 1~2 h |
| **1 临时工具链** | 第 5 章 | 宿主编译进 `$LFS/tools`：Binutils pass1 → GCC pass1 → Linux API headers → Glibc → libstdc++；进入 chroot | `$LFS/tools/bin/x86_64-lfs-linux-gnu-gcc -v` 可用；`ldd` 不指向宿主 | 2~3 h |
| **2 交叉工具链** | 第 6 章 | chroot 内：M4、Ncurses、Bash、Coreutils、Diffutils、File、Findutils、Gawk、Grep、Gzip、Make、Patch、Sed、Tar、Xz → Binutils pass2 → GCC pass2（GMP/MPFR/MPC）→ Gettext、Bison、Perl、Python、Texinfo、Util-linux、Udev 等；清理调试符号 | 打 `snapshots/ch06-tools.tar` 快照；工具链 sanity check（编译并运行 hello） | 3~5 h |
| **3 临时系统** | 第 7 章 | chroot 内再编一批“够用”的工具（Bash/Coreutils/…/Gettext/Bc/Python/Perl/Texinfo/Util-linux/E2fsprogs），为正式系统铺路，完成后删除临时工具 | 打 `snapshots/ch07-temp.tar` 快照 | 2~3 h |
| **4 正式系统** | 第 8 章 | FHS 目录、`lfs` 用户、约 80 个包（glibc、zlib、openssl、systemd、dbus、kmod、util-linux、python、perl、vim……）全部 DESTDIR 安装并登记清单 | `snapshots/ch08-base.tar`；`chroot` 内 `/bin/bash --version` 正常 | 4~8 h（机器时间占大头） |
| **5 引导配置** | 第 9 章 | systemd 基础配置、网络（systemd-networkd + 静态/DHCP）、时区、locale、`/etc/fstab`、hostname、root 密码、udev 规则 | `systemctl list-units` 可运行；网络可达（QEMU user-net） | 1~2 h |
| **6 内核** | 第 10 章 | 编译 Linux 内核（x86_64，启用 ext4、virtio-blk/net/pci、EFI stub 等），安装到 `/boot`，生成 GRUB 配置 | `vmlinuz` + GRUB 就绪；`snapshots/ch10-done.tar` | 1~2 h |
| **7 启动验证** | 第 11 章 | UEFI(OVMF) 下 QEMU 启动 `lfs.img`；登录、`uname -a`、检查设备/网络；**用新系统自举重编 binutils、gcc、bash** 认证工具链自洽；写 `lfs-release` | QEMU 截图 + 启动日志 `logs/boot-ok.log`；自举三件套通过 | 2~3 h |
| **8 收尾与发布** | — | `xorriso + grub-mkrescue` 产出可启动 ISO；可选 `dd` 到 U 盘上真机；把脚本整理成 `make all` 一键流水线 | `images/build-my-linux.iso` 可启动 | 视情况 |

合计：纯手工跟书约 3~5 个晚上；若脚本化并复用快照，重跑一遍约 2~4 小时机器时间。

## 5. 检查点与回滚

- 每个阶段结束都打一份 tar 快照到 `snapshots/`（`tar -cpf snapshots/chXX.tar -C $LFS .`），失败直接回滚，不必从头再来。
- 源码校验：`ssources/` 下载后统一 `md5sum -c md5sums`；任何包的版本都必须与书一致。
- 每次 chroot 前检查 `$LFS` 是否挂载、`LFS`/`PATH` 是否指向 `$LFS/tools/bin`，避免误用宿主工具链。
- 每个包的 `configure/make/check` 输出重定向到 `logs/<pkg>.log`，出错可回溯。

## 6. 已知坑（提前规避）

1. **宿主/目标链接器混淆**：宿主是 Arch + glibc 2.44，chroot 后务必 `env -i` 干净环境 + `PATH=/usr/bin:/bin`（临时工具阶段为 `$LFS/tools/bin`），否则可能链接到宿主库。
2. **chroot 内 systemd 相关挂载**：需挂载 `/dev`、`/dev/pts`、`/run`、`/proc`、`/sys`（`--bind` / `--rbind`），否则 udev、systemd 工具报错。
3. **循环设备分区**：`losetup -P /dev/loopX lfs.img` 后分区是 `/dev/loopXp1`、`p2`；`grub-install` 目标用 `--efi-directory` + `--bootloader-id`，UEFI 需 OVMF 固件（`/usr/share/edk2/x64/OVMF.fd` 或 `edk2-ovmf` 包路径）。
4. **内核配置**：QEMU 里必须内置 `CONFIG_VIRTIO_BLK / VIRTIO_PCI / VIRTIO_NET / EXT4_FS / EFI_STUB`（若用 UEFI 直接 stub 启动或 GRUB EFI），否则“找不到根设备/内核 panic”。若内核支持模块，注意 initramfs 问题——最省事是把这些直接内建（`=y`）。
5. **时间**：用 `--jobs=$(nproc)`，但 GCC/glibc 等个别包对并行敏感，出问题就单线程重试。
6. **不要** 在宿主真机上直接执行目标系统 `/bin` 里的程序，也不要 `chroot` 之后在宿主角落里 `rm -rf $LFS` 忘记变量为空——脚本里一律 `set -u` + 校验路径非空。

## 7. 后续（BLFS 与自研方向）

- BLFS：OpenSSH、git、tmux、curl、Python 生态；再上 X11/Wayland + 轻量桌面（i3/sway）。
- 自研：把 `init` 换成自己写的 C 程序（PID 1）；写一个最小 shell；用 musl 交叉编译纯静态系统。
- 包管理：从 `/var/lib/lfs/manifest` 起步，做带 hash 的简单包管理器（类似 pkg-utils），最终向 `pacman` 风格演进。
- 自动化：把各阶段固化成 `scripts/NN-*.sh`，配合 `sources/` 缓存做到“一条命令从零构建”。

## 8. 下一步

1. 安装缺失依赖：`sudo pacman -S --needed bc mtools dosfstools`
2. 建盘与用户：`scripts/00-prepare.sh`（阶段 0）
3. 下载并校验 `sources/`，随后进入阶段 1。
