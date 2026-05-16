#!/bin/bash

# Pedir contraseña sudo al inicio y mantenerla activa durante toda la instalación
sudo -v
while true; do sudo -v; sleep 60; done &
SUDO_KEEP_ALIVE=$!

# Crear swapfile de tamaño dinámico según la RAM disponible
# Con hibernación el swap debe ser >= RAM para poder volcar toda la memoria
# chattr +C desactiva CoW en btrfs (necesario para que el kernel acepte el swapfile)
# en ext4 chattr +C no tiene efecto, así que es seguro ejecutarlo en cualquier caso
echo "Configurando swap ........................."
if [ -z "$(swapon --show)" ]; then
    RAM_MB=$(awk '/MemTotal/ { printf "%d", $2 / 1024 }' /proc/meminfo)
    if [ "$RAM_MB" -le 4096 ]; then
        SWAP_MB=4096
    else
        SWAP_MB=$RAM_MB
    fi
    sudo touch /swapfile
    sudo chattr +C /swapfile
    sudo dd if=/dev/zero of=/swapfile bs=1M count=$SWAP_MB status=progress
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile

    # Activar zswap en caliente para esta sesión
    echo 1      | sudo tee /sys/module/zswap/parameters/enabled
    echo lzo-rle | sudo tee /sys/module/zswap/parameters/compressor
    echo zsmalloc | sudo tee /sys/module/zswap/parameters/zpool
    echo 30     | sudo tee /sys/module/zswap/parameters/max_pool_percent
    echo 1      | sudo tee /sys/module/zswap/parameters/shrinker_enabled

    # Hacer el swapfile persistente en fstab
    if ! grep -q "/swapfile" /etc/fstab; then
        echo "/swapfile none swap sw 0 0" | sudo tee -a /etc/fstab
    fi
fi

# Configurar zswap via kernel cmdline en GRUB
# Se añaden al archivo de configuración de GRUB si existe
if [ -f /etc/default/grub ]; then
    if ! grep -q "zswap.enabled=1" /etc/default/grub; then
        sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 zswap.enabled=1 zswap.compressor=lzo-rle zswap.zpool=zsmalloc zswap.max_pool_percent=30 zswap.shrinker_enabled=1"/' /etc/default/grub
        sudo update-grub
    fi
fi

# Actualizar el sistema, añadir repositorios non-free y multilib
echo "Actualizando sistema ........................."
sudo xbps-install -Syu xbps
sudo xbps-install -Sy xmirror void-repo-nonfree void-repo-multilib void-repo-multilib-nonfree
sudo xmirror --set https://repo-fastly.voidlinux.org/
sudo xbps-install -Syu

# Instalar los paquetes necesarios y recomendados
echo "Instalando escritorio ........................."
sudo xbps-install -Sy \
kde-plasma kde-baseapps qt5-wayland qt6-wayland xorg-server-xwayland mesa-dri xf86-input-libinput NetworkManager \
pipewire wireplumber fonts-roboto-ttf dejavu-fonts-ttf chromium-qt6 bash-completion pciutils

# Habilitar servicios
[ -e /var/service/dbus ]           || sudo ln -s /etc/sv/dbus /var/service/
[ -e /var/service/NetworkManager ] || sudo ln -s /etc/sv/NetworkManager /var/service/
[ -e /var/service/sddm ]           || sudo ln -s /etc/sv/sddm /var/service/

# Copiar los lanzadores de sonido para el usuario actual
mkdir -p ~/.config/autostart
cp /usr/share/applications/pipewire.desktop ~/.config/autostart/
cp /usr/share/applications/pipewire-pulse.desktop ~/.config/autostart/
cp /usr/share/applications/wireplumber.desktop ~/.config/autostart/

# Copiar los lanzadores de sonido para los futuros usuarios
sudo mkdir -p /etc/skel/.config/autostart
sudo cp /usr/share/applications/pipewire.desktop /etc/skel/.config/autostart/
sudo cp /usr/share/applications/pipewire-pulse.desktop /etc/skel/.config/autostart/
sudo cp /usr/share/applications/wireplumber.desktop /etc/skel/.config/autostart/

# instalar guest tools según el hipervisor detectado
SYS_VENDOR=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
if echo "$SYS_VENDOR" | grep -qi "qemu\|red hat"; then
    HV_DESC="QEMU/KVM"
    HV_SUGGESTED="spice-vdagent"
    HV_SERVICE="spice-vdagentd"
elif echo "$SYS_VENDOR" | grep -qi "innotek\|virtualbox"; then
    HV_DESC="VirtualBox"
    HV_SUGGESTED="virtualbox-ose-guest"
    HV_SERVICE="vboxservice"
elif echo "$SYS_VENDOR" | grep -qi "vmware"; then
    HV_DESC="VMware"
    HV_SUGGESTED="open-vm-tools"
    HV_SERVICE="vmtoolsd"
else
    HV_DESC=""
    HV_SUGGESTED=""
    HV_SERVICE=""
fi

HV_MENU=false
if [ -n "$HV_SUGGESTED" ]; then
    echo "Parece que estás en una VM $HV_DESC"
    read -rp "¿Deseas instalar los guest tools $HV_SUGGESTED? [s/N]: " RESP
    if echo "$RESP" | grep -qi "^s"; then
        sudo xbps-install -Sy $HV_SUGGESTED
        [ -e /var/service/$HV_SERVICE ] || sudo ln -s /etc/sv/$HV_SERVICE /var/service/
    else
        HV_MENU=true
    fi
else
    HV_MENU=true
fi

if $HV_MENU; then
    echo "Guest tools disponibles (dejar vacío para omitir):"
    echo "  1) spice-vdagent        (QEMU/KVM)"
    echo "  2) virtualbox-ose-guest (VirtualBox)"
    echo "  3) open-vm-tools        (VMware)"
    echo "  4) No instalar nada"
    read -rp "Opción [1-4]: " OPT
    case "$OPT" in
        1) sudo xbps-install -Sy spice-vdagent
           [ -e /var/service/spice-vdagentd ] || sudo ln -s /etc/sv/spice-vdagentd /var/service/ ;;
        2) sudo xbps-install -Sy virtualbox-ose-guest
           [ -e /var/service/vboxservice ] || sudo ln -s /etc/sv/vboxservice /var/service/ ;;
        3) sudo xbps-install -Sy open-vm-tools
           [ -e /var/service/vmtoolsd ] || sudo ln -s /etc/sv/vmtoolsd /var/service/ ;;
        *) echo "No se instalarán guest tools" ;;
    esac
fi

# Hardware real: instalar driver VA-API según la GPU detectada
GPU=$(lspci 2>/dev/null | grep -i "vga\|3d\|display")
if echo "$GPU" | grep -qi "intel"; then
    if echo "$GPU" | grep -qiE "broadwell|skylake|kaby|coffee|comet|ice|tiger|alder|raptor|meteor"; then
        GPU_DESC="Intel moderno (Gen8+)"
        GPU_SUGGESTED="intel-media-driver"
    else
        GPU_DESC="Intel antiguo (Gen4-7)"
        GPU_SUGGESTED="libva-intel-driver"
    fi
elif echo "$GPU" | grep -qi "amd\|radeon"; then
    GPU_DESC="AMD/Radeon"
    GPU_SUGGESTED="mesa-vaapi mesa-vdpau"
elif echo "$GPU" | grep -qi "nvidia"; then
    GPU_DESC="NVIDIA"
    GPU_SUGGESTED="nvidia-dkms nvidia-vaapi-driver"
else
    GPU_DESC=""
    GPU_SUGGESTED=""
fi

INSTALL_MENU=false
if [ -n "$GPU_SUGGESTED" ]; then
    echo "Parece que estás usando GPU $GPU_DESC ($GPU)"
    read -rp "¿Deseas instalar el driver $GPU_SUGGESTED? [s/N]: " RESP
    if echo "$RESP" | grep -qi "^s"; then
        sudo xbps-install -Sy $GPU_SUGGESTED libva-utils
    else
        INSTALL_MENU=true
    fi
else
    echo "No se ha podido detectar la GPU automáticamente."
    INSTALL_MENU=true
fi

if $INSTALL_MENU; then
    echo "Drivers disponibles:"
    echo "  1) intel-media-driver  (Intel Gen8+)"
    echo "  2) libva-intel-driver  (Intel antiguo)"
    echo "  3) mesa-vaapi mesa-vdpau  (AMD)"
    echo "  4) nvidia-dkms nvidia-vaapi-driver  (NVIDIA)"
    echo "  5) No instalar nada"
    read -rp "Opción [1-5]: " OPT
    case "$OPT" in
        1) sudo xbps-install -Sy intel-media-driver libva-utils ;;
        2) sudo xbps-install -Sy libva-intel-driver libva-utils ;;
        3) sudo xbps-install -Sy mesa-vaapi mesa-vdpau libva-utils ;;
        4) sudo xbps-install -Sy nvidia-dkms nvidia-vaapi-driver libva-utils ;;
        *) echo "No se instalará ningún driver VA-API" ;;
    esac
fi

echo "Instalación finalizada, puede reiniciar"
kill $SUDO_KEEP_ALIVE