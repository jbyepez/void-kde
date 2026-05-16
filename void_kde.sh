#!/bin/bash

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

# instalar guest tools según el hipervisor detectado
SYS_VENDOR=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
if echo "$SYS_VENDOR" | grep -qi "qemu\|red hat"; then
    sudo xbps-install -Sy spice-vdagent
    [ -e /var/service/spice-vdagentd ] || sudo ln -s /etc/sv/spice-vdagentd /var/service/
elif echo "$SYS_VENDOR" | grep -qi "innotek\|virtualbox"; then
    sudo xbps-install -Sy virtualbox-ose-guest
    [ -e /var/service/vboxservice ] || sudo ln -s /etc/sv/vboxservice /var/service/
elif echo "$SYS_VENDOR" | grep -qi "vmware"; then
    sudo xbps-install -Sy open-vm-tools
    [ -e /var/service/vmtoolsd ] || sudo ln -s /etc/sv/vmtoolsd /var/service/
else
    # Hardware real: instalar driver VA-API según la GPU detectada
    GPU=$(lspci 2>/dev/null | grep -i "vga\|3d\|display")
    if echo "$GPU" | grep -qi "intel"; then
        sudo xbps-install -Sy intel-media-driver libva-utils
    elif echo "$GPU" | grep -qi "amd\|radeon"; then
        sudo xbps-install -Sy mesa-vaapi mesa-vdpau libva-utils
    elif echo "$GPU" | grep -qi "nvidia"; then
        sudo xbps-install -Sy nvidia-dkms nvidia-vaapi-driver libva-utils
    fi
fi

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

echo "Instalación finalizada, puede reiniciar"