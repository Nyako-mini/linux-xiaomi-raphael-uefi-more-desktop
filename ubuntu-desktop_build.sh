#!/bin/sh
set -e

if [ "$(id -u)" -ne 0 ]
then
  echo "rootfs can only be built as root"
  exit
fi

DESKTOP_ENV="$1"
KERNEL_VERSION="$2"

echo "========================================="
echo "开始构建 Ubuntu Desktop 镜像"
echo "桌面环境: $DESKTOP_ENV"
echo "内核版本: $KERNEL_VERSION"
echo "========================================="

UBUNTU_VERSION="noble"

echo "创建根文件系统镜像..."
truncate -s 10G rootfs.img
mkfs.ext4 -F rootfs.img
mkdir -p rootdir
mount -o loop rootfs.img rootdir

echo "使用 debootstrap 构建基础系统..."
debootstrap --arch=arm64 $UBUNTU_VERSION rootdir https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/

echo "绑定系统目录..."
mount --bind /dev rootdir/dev
mount --bind /dev/pts rootdir/dev/pts
mount --bind /proc rootdir/proc
mount --bind /sys rootdir/sys

echo "配置网络和主机名..."
echo "nameserver 1.1.1.1" | tee rootdir/etc/resolv.conf
echo "xiaomi-raphael" | tee rootdir/etc/hostname
echo "127.0.0.1 localhost
127.0.1.1 xiaomi-raphael" | tee rootdir/etc/hosts

export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:\$PATH
export DEBIAN_FRONTEND=noninteractive

cat > rootdir/etc/apt/sources.list << 'EOF'
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/ noble main restricted universe multiverse
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/ noble-updates main restricted universe multiverse
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/ noble-backports main restricted universe multiverse
deb http://ports.ubuntu.com/ubuntu-ports/ noble-security main restricted universe multiverse
EOF

echo "更新系统..."
chroot rootdir apt update
chroot rootdir apt upgrade -y

echo "安装基础软件包..."
chroot rootdir apt install -y bash-completion sudo apt-utils ssh openssh-server nano systemd-boot initramfs-tools chrony curl wget dnsmasq iptables iproute2

echo "安装设备特定软件包..."
chroot rootdir apt install -y rmtfs protection-domain-mapper tqftpserv

echo "安装中文语言支持..."
chroot rootdir apt install -y locales locales-all tzdata
chroot rootdir apt install -y \
  fonts-arphic-uming \
  language-pack-gnome-zh-hans-base \
  language-pack-zh-hans-base \
  language-pack-zh-hans \
  language-pack-gnome-zh-hans \
  fonts-arphic-ukai \
  fonts-noto-cjk \
  fonts-noto-cjk-extra \
  gnome-user-docs-zh-hans \
  libopencc-data \
  libmarisa0 \
  libopencc1.1 \
  libpinyin-data \
  libpinyin15 \
  ibus-libpinyin \
  ibus-table \
  ibus-table-wubi \
  language-pack-gnome-zh-hant-base \
  language-pack-zh-hant-base \
  language-pack-zh-hant \
  language-pack-gnome-zh-hant \
  libchewing3-data \
  libchewing3 \
  ibus-chewing \
  ibus-table-cangjie3 \
  ibus-table-cangjie5 \
  ibus-table-quick-classic
  
chroot rootdir sed -i 's/^# *zh_CN.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' /etc/locale.gen
chroot rootdir locale-gen zh_CN.UTF-8
chroot rootdir update-locale LANG=zh_CN.UTF-8 LANGUAGE=zh_CN:zh
echo "Asia/Shanghai" | tee rootdir/etc/timezone
chroot rootdir ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
chroot rootdir dpkg-reconfigure -f noninteractive tzdata

sed -i '/ConditionKernelVersion/d' rootdir/lib/systemd/system/pd-mapper.service 2>/dev/null || true

echo "========================================="
echo "安装内核包"
echo "========================================="

echo "复制内核包到目标系统..."
if [ -d "xiaomi-raphael-debs_$KERNEL_VERSION" ]; then
  cp xiaomi-raphael-debs_$KERNEL_VERSION/*.deb rootdir/tmp/ 2>/dev/null || true
  echo "已复制以下文件:"
  ls -la xiaomi-raphael-debs_$KERNEL_VERSION/
else
  echo "错误: 内核包目录 xiaomi-raphael-debs_$KERNEL_VERSION 不存在"
  exit 1
fi

echo "安装内核包..."
chroot rootdir /bin/bash << 'EOF'
set -e

apt-get update

echo "安装基础依赖包..."
apt-get install -y \
    alsa-ucm-conf \
    firmware-sof-signed \
    wireplumber \
    pipewire \
    pipewire-pulse \
    libspa-0.2-bluetooth || true

cd /tmp

echo "验证deb包完整性..."
for deb in *.deb; do
    if [ -f "$deb" ]; then
        echo "验证 $deb..."
        if ! dpkg-deb -I "$deb" > /dev/null 2>&1; then
            echo "警告: $deb 可能已损坏，跳过安装"
            rm -f "$deb"
        fi
    fi
done

echo "安装内核包..."
for deb in *.deb; do
    if [ -f "$deb" ]; then
        echo "安装 $deb..."
        dpkg -i "$deb" 2>/dev/null || true
    fi
done

echo "修复依赖关系..."
apt-get install -f -y

if dpkg -l | grep alsa-xiaomi-raphael >/dev/null 2>&1; then
    echo "重新配置 alsa-xiaomi-raphael..."
    dpkg --configure alsa-xiaomi-raphael || true
fi

apt-get install -f -y

rm -f /tmp/*.deb 2>/dev/null || true

EOF

echo "内核包安装完成"

echo "========================================="
echo "安装桌面环境: $DESKTOP_ENV"
echo "========================================="

echo "安装基础图形支持..."
chroot rootdir apt install -y \
    xorg \
    xserver-xorg-core \
    xserver-xorg-input-all \
    xserver-xorg-video-all \
    mesa-utils \
    mesa-utils-extra \
    libgl1-mesa-dri \
    libgl1-mesa-dev \
    mesa-vulkan-drivers \
    libglx-mesa0 \
    libglx0 \
    libgl1 \
    pulseaudio \
    pulseaudio-module-bluetooth \
    pulseaudio-utils \
    alsa-utils \
    bluez \
    bluez-tools \
    blueman \
    network-manager-gnome \
    network-manager-openvpn \
    network-manager-openvpn-gnome \
    network-manager-pptp \
    network-manager-pptp-gnome \
    network-manager-vpnc \
    network-manager-vpnc-gnome

case "$DESKTOP_ENV" in
    "phosh-core")
        echo "安装 Phosh Core 桌面环境..."
        chroot rootdir apt install -y \
            phosh-core
        chroot rootdir systemctl enable phosh

        echo "Phosh Core 桌面环境安装完成"
        ;;
    "phosh-full")
        echo "安装 Phosh Full 桌面环境..."
        chroot rootdir apt install -y \
            phosh-core
        chroot rootdir systemctl enable phosh

        echo "Phosh full 桌面环境安装完成"
        ;;
    "phosh-phone")
        echo "安装 Phosh Phone 桌面环境..."
        chroot rootdir apt install -y \
            phosh-phone
        chroot rootdir systemctl enable phosh

        echo "Phosh Phone 桌面环境安装完成"
        ;;
    "gnome-full")
        echo "安装 GNOME Full 桌面环境..."
        chroot rootdir apt install -y \
            ubuntu-desktop \
            ubuntu-desktop-minimal \
            gdm3 \
            gnome-shell \
            gnome-session \
            ubuntu-session \
            gnome-initial-setup \
            gnome-tweaks \
            gnome-shell-extensions \
            gnome-control-center \
            gnome-settings-daemon \
            gnome-shell-extension-prefs \
            gnome-software \
            gnome-software-plugin-flatpak \
            gnome-software-plugin-snap \
            yaru-theme-gnome-shell \
            yaru-theme-gtk \
            yaru-theme-icon \
            ubuntu-wallpapers \
            network-manager-gnome \
            gnome-bluetooth \
            gnome-power-manager \
            pulseaudio \
            pulseaudio-module-bluetooth \
            pavucontrol
            
        mkdir -p rootdir/var/lib/gdm
        touch rootdir/var/lib/gdm/run-initial-setup
        chroot rootdir systemctl enable gdm3

        echo "GNOME 桌面环境安装完成"
        ;;
    "xfce-full")
        echo "安装 Xfce Full 桌面环境..."

        chroot rootdir apt remove -y --purge gdm3 ubuntu-session gnome-shell || true
        chroot rootdir apt autoremove -y --purge

        chroot rootdir apt install -y \
            xubuntu-desktop \
            lightdm \
            xfce4-terminal \
            thunar \
            mousepad \
            ristretto \
            network-manager-gnome \
            pulseaudio \
            pulseaudio-module-bluetooth \
            pavucontrol \
            blueman \
            firefox

        chroot rootdir systemctl enable lightdm
        chroot rootdir ln -sf /lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service

        mkdir -p rootdir/etc/lightdm/lightdm.conf.d
        cat > rootdir/etc/lightdm/lightdm.conf.d/50-xfce.conf << 'LIGHTDM_CONF'
[Seat:*]
user-session=xfce
autologin-user=user
autologin-user-timeout=0
LIGHTDM_CONF

        echo "Xfce 桌面环境安装完成"
        ;;
    "kde-full")
        echo "安装 KDE Plasma Full 桌面环境..."

        chroot rootdir apt remove -y --purge gdm3 ubuntu-session gnome-shell || true
        chroot rootdir apt autoremove -y --purge
    
        chroot rootdir apt install -y \
            kubuntu-desktop \
            sddm \
            konsole \
            dolphin \
            kate \
            gwenview \
            ark \
            kcalc \
            systemsettings \
            plasma-nm \
            bluedevil \
            pulseaudio-module-bluetooth \
            firefox \
            libreoffice

        chroot rootdir systemctl enable sddm
        chroot rootdir ln -sf /lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
    
        mkdir -p rootdir/etc/sddm.conf.d
        cat > rootdir/etc/sddm.conf.d/autologin.conf << 'SDDM_CONF'
[Autologin]
User=user
Session=plasma

[Theme]
Current=breeze
CursorTheme=breeze_cursors
Font=Noto Sans,10,-1,5,50,0,0,0,0,0
SDDM_CONF

        mkdir -p rootdir/etc/skel/.config
        cat > rootdir/etc/skel/.config/kdeglobals << 'KDEGLOBALS'
[KDE]
SingleClick=false
ShowIconsInMenuButtons=false
ShowIconsOnPushButtons=false

[Locale]
Language=zh_CN
Country=cn
KDEGLOBALS
        
        echo "KDE Plasma 桌面环境安装完成"
        ;;
    *)
        echo "错误: 未知的桌面环境: $DESKTOP_ENV"
        exit 1
        ;;
esac

echo "创建默认用户..."
if ! chroot rootdir id -u user >/dev/null 2>&1; then
    chroot rootdir useradd -m -G sudo -s /bin/bash user
fi
echo "user:userpasswd" | chroot rootdir chpasswd
echo "root:rootpasswd" | chroot rootdir chpasswd

echo "========================================="
echo "修复 initramfs-tools、brltty 和 plymouth 配置问题..."
echo "========================================="

chroot rootdir /bin/bash << 'EOF'
set -e

echo "步骤1: 重新配置所有未配置的包..."
dpkg --configure -a || true

if dpkg -s plymouth >/dev/null 2>&1; then
    echo "步骤2: 检测到 plymouth，检查其 initramfs hook..."
    
    if [ -f /usr/share/initramfs-tools/hooks/plymouth ]; then
        echo "备份原始的 plymouth hook..."
        cp /usr/share/initramfs-tools/hooks/plymouth /usr/share/initramfs-tools/hooks/plymouth.bak
        
        echo "创建修复的 plymouth hook..."
        cat > /usr/share/initramfs-tools/hooks/plymouth << 'PLYMOUTH_HOOK'
#!/bin/sh

PREREQ=""
prereqs()
{
    echo "$PREREQ"
}

case $1 in
prereqs)
    prereqs
    exit 0
    ;;
esac

. /usr/share/initramfs-tools/hook-functions

if [ -x /usr/bin/plymouth ]; then
    copy_exec /usr/bin/plymouth /usr/bin/plymouth
fi

if [ -d /usr/share/plymouth ]; then
    mkdir -p "${DESTDIR}/usr/share/plymouth"
    cp -a /usr/share/plymouth/* "${DESTDIR}/usr/share/plymouth/" 2>/dev/null || true
fi

if [ -f /etc/plymouth/plymouthd.conf ]; then
    mkdir -p "${DESTDIR}/etc/plymouth"
    cp -a /etc/plymouth/plymouthd.conf "${DESTDIR}/etc/plymouth/"
fi

if [ -d /lib/modules/plymouth ]; then
    copy_modules_dir plymouth
fi

exit 0
PLYMOUTH_HOOK
        chmod +x /usr/share/initramfs-tools/hooks/plymouth
        echo "已创建修复的 plymouth hook"
    fi
fi

if dpkg -s brltty >/dev/null 2>&1; then
    echo "步骤3: 检测到 brltty，检查其 initramfs hook..."
    
    if [ -f /usr/share/initramfs-tools/hooks/brltty ]; then
        cp /usr/share/initramfs-tools/hooks/brltty /usr/share/initramfs-tools/hooks/brltty.bak
        
        cat > /usr/share/initramfs-tools/hooks/brltty << 'BRLTTY_HOOK'
#!/bin/sh
PREREQ=""
prereqs()
{
    echo "$PREREQ"
}
case $1 in
prereqs)
    prereqs
    exit 0
    ;;
esac
. /usr/share/initramfs-tools/hook-functions
if [ -x /usr/bin/brltty ]; then
    copy_exec /usr/bin/brltty /usr/bin/brltty
fi
if [ -d /etc/brltty ]; then
    mkdir -p "${DESTDIR}/etc/brltty"
    cp -a /etc/brltty/* "${DESTDIR}/etc/brltty/" 2>/dev/null || true
fi
exit 0
BRLTTY_HOOK
        chmod +x /usr/share/initramfs-tools/hooks/brltty
        echo "已创建修复的 brltty hook"
    fi
fi

echo "步骤4: 修复依赖关系..."
apt-get install -f -y

echo "步骤5: 手动更新 initramfs..."
rm -f /boot/initrd.img-* 2>/dev/null || true

if ls /lib/modules/* >/dev/null 2>&1; then
    for kernel in /lib/modules/*; do
        if [ -d "$kernel" ]; then
            version=$(basename "$kernel")
            echo "  为内核 $version 生成 initramfs..."
            if update-initramfs -c -k "$version" 2>/dev/null; then
                echo "  内核 $version 的 initramfs 生成成功"
            else
                echo "  内核 $version 的 initramfs 生成失败，尝试强制模式..."
                mkinitramfs -o /boot/initrd.img-$version $version 2>/dev/null || true
            fi
        fi
    done
else
    echo "步骤5: 未找到内核模块，尝试通用 initramfs 更新..."
    update-initramfs -u 2>/dev/null || true
fi

if [ -f /usr/share/initramfs-tools/hooks/plymouth.bak ]; then
    echo "步骤6: 恢复原始 plymouth hook..."
    mv /usr/share/initramfs-tools/hooks/plymouth.bak /usr/share/initramfs-tools/hooks/plymouth
fi

if [ -f /usr/share/initramfs-tools/hooks/brltty.bak ]; then
    echo "步骤7: 恢复原始 brltty hook..."
    mv /usr/share/initramfs-tools/hooks/brltty.bak /usr/share/initramfs-tools/hooks/brltty
fi

echo "步骤8: 检查最终状态..."
dpkg -l initramfs-tools plymouth brltty 2>/dev/null | grep -E '^(ii|hi)' || true

echo "修复完成！"
EOF

echo "========================================="
echo "清理系统缓存和临时文件..."
echo "========================================="

chroot rootdir /bin/bash << 'EOF'
echo "清理 apt 缓存..."
apt-get clean
apt-get autoclean
apt-get autoremove --purge -y

echo "清理临时文件..."
rm -rf /tmp/*
rm -rf /var/tmp/*
rm -rf /var/cache/apt/archives/*.deb

echo "清理日志文件..."
find /var/log -type f -name "*.log" -exec truncate -s 0 {} \;
find /var/log -type f -name "*.gz" -delete
find /var/log -type f -name "*.old" -delete
journalctl --rotate --vacuum-time=1d 2>/dev/null || true

echo "清理 bash 历史..."
rm -f /root/.bash_history
rm -f /home/*/.bash_history 2>/dev/null || true

echo "清理用户缓存..."
rm -rf /home/*/.cache/* 2>/dev/null || true

echo "清理后磁盘使用情况:"
df -h /
EOF

echo "清理完成！"

echo "配置 USB NCM 网络..."
cat > rootdir/etc/dnsmasq.d/usb-ncm.conf << 'EOF'
interface=usb0
bind-dynamic
port=0
dhcp-authoritative
dhcp-range=172.16.42.2,172.16.42.254,255.255.255.0,1h
dhcp-option=3,172.16.42.1
EOF

echo "net.ipv4.ip_forward=1" | tee rootdir/etc/sysctl.d/99-usb-ncm.conf
chroot rootdir systemctl enable dnsmasq 2>/dev/null || true

cat > rootdir/usr/local/sbin/setup-usb-ncm.sh << 'EOF'
#!/bin/sh
set -e
modprobe libcomposite 2>/dev/null || true
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true
G=/sys/kernel/config/usb_gadget/g1
mkdir -p $G
echo 0x1d6b > $G/idVendor
echo 0x0104 > $G/idProduct
echo 0x0200 > $G/bcdUSB
mkdir -p $G/strings/0x409
echo xiaomi-raphael > $G/strings/0x409/manufacturer
echo NCM > $G/strings/0x409/product
echo $(cat /etc/machine-id) > $G/strings/0x409/serialnumber 2>/dev/null || echo "12345678" > $G/strings/0x409/serialnumber
mkdir -p $G/configs/c.1
mkdir -p $G/configs/c.1/strings/0x409
echo NCM > $G/configs/c.1/strings/0x409/configuration
mkdir -p $G/functions/ncm.usb0
ln -sf $G/functions/ncm.usb0 $G/configs/c.1/ 2>/dev/null || true
UDC=$(ls /sys/class/udc | head -n 1)
if [ -n "$UDC" ]; then
    echo $UDC > $G/UDC
fi
ip link set usb0 up 2>/dev/null || true
ip addr add 172.16.42.1/24 dev usb0 2>/dev/null || true
OUT=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $5; exit}')
if [ -n "$OUT" ]; then
    sysctl -w net.ipv4.ip_forward=1 >/dev/null
    iptables -t nat -C POSTROUTING -o $OUT -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -o $OUT -j MASQUERADE
    iptables -C FORWARD -i $OUT -o usb0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -A FORWARD -i $OUT -o usb0 -m state --state RELATED,ESTABLISHED -j ACCEPT
    iptables -C FORWARD -i usb0 -o $OUT -j ACCEPT 2>/dev/null || iptables -A FORWARD -i usb0 -o $OUT -j ACCEPT
fi
systemctl restart dnsmasq 2>/dev/null || true
EOF
chmod +x rootdir/usr/local/sbin/setup-usb-ncm.sh

cat > rootdir/etc/systemd/system/usb-ncm.service << 'EOF'
[Unit]
Description=USB CDC-NCM gadget setup
After=network.target
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/setup-usb-ncm.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
chroot rootdir systemctl enable usb-ncm 2>/dev/null || true

echo "安装 EFI 支持..."
chroot rootdir apt install -y grub-efi-arm64

sed --in-place 's/^#GRUB_DISABLE_OS_PROBER=false/GRUB_DISABLE_OS_PROBER=false/' rootdir/etc/default/grub 2>/dev/null || true
sed --in-place 's/GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"/GRUB_CMDLINE_LINUX_DEFAULT=""/' rootdir/etc/default/grub 2>/dev/null || true

mkdir -p rootdir/boot/efi

echo "创建 fstab..."
echo "PARTLABEL=linux / ext4 errors=remount-ro,x-systemd.growfs 0 1
PARTLABEL=esp /boot/efi vfat umask=0077 0 1" | tee rootdir/etc/fstab

echo "配置 SSH..."
echo "PermitRootLogin yes" | tee -a rootdir/etc/ssh/sshd_config
echo "PasswordAuthentication yes" | tee -a rootdir/etc/ssh/sshd_config

echo "设置默认启动目标..."
chroot rootdir systemctl set-default graphical.target 2>/dev/null || true

echo "清理 apt 缓存..."
chroot rootdir apt clean

rm -f rootdir/lib/firmware/reg*

echo "卸载挂载点..."
umount rootdir/sys 2>/dev/null || true
umount rootdir/proc 2>/dev/null || true
umount rootdir/dev/pts 2>/dev/null || true
umount rootdir/dev 2>/dev/null || true
umount rootdir 2>/dev/null || true

rm -d rootdir 2>/dev/null || true

echo '========================================='
echo '构建完成！'
echo '桌面环境: $DESKTOP_ENV'
echo 'cmdline for legacy boot: "root=PARTLABEL=linux"'
echo '========================================='
