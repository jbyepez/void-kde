#!/bin/bash

# Crear swapfile de tamaño dinámico según la RAM disponible
# Con hibernación el swap debe ser >= RAM para poder volcar toda la memoria
# chattr +C desactiva CoW en btrfs (necesario para que el kernel acepte el swapfile)
# en ext4 chattr +C no tiene efecto, así que es seguro ejecutarlo en cualquier caso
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

# Actualizar el sistema
sudo xbps-install -Syu xbps
sudo xbps-install -Syu

# Instalar los paquetes necesarios y recomendados
sudo xbps-install -Sy \
kde-plasma kde-baseapps qt5-wayland qt6-wayland plasma-wayland-protocols xorg-server-xwayland mesa-dri xf86-input-libinput NetworkManager \
pipewire wireplumber alsa-utils fonts-roboto-ttf dejavu-fonts-ttf chromium-qt6

# instalar xf86-video-qxl para VM, habría que instalar xf86-video-<x> según la tarjeta de vídeo
#sudo xbps-install -S xf86-video-qxl

# Una mejora para la VM:
#sudo xbps-install -S spice-vdagent
#sudo ln -s /etc/sv/spice-vdagentd /var/service/

# Habilitar servicios
sudo ln -s /etc/sv/dbus /var/service/
sudo ln -s /etc/sv/NetworkManager /var/service/
sudo ln -s /etc/sv/sddm /var/service/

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
