#!/bin/bash

# Pedir contraseña sudo al inicio y mantenerla activa durante toda la instalación
sudo -v
while true; do sudo -v; sleep 60; done &
SUDO_KEEP_ALIVE=$!

# Crear swapfile de tamaño dinámico según la RAM disponible
# Con hibernación el swap debe ser >= RAM para poder volcar toda la memoria
# chattr +C desactiva CoW en btrfs (necesario para que el kernel acepte el swapfile)
# en ext4 chattr +C no tiene efecto, así que es seguro ejecutarlo en cualquier caso
echo "
Configurando swap .........................
"
if [ -z "$(swapon --show)" ]; then
    RAM_MB=$(awk '/MemTotal/ { printf "%d", $2 / 1024 }' /proc/meminfo)
    if [ "$RAM_MB" -le 4096 ]; then
        SWAP_MB=4096
    else
        SWAP_MB=$RAM_MB
    fi
    sudo touch /swapfile
    sudo chattr +C /swapfile
    sudo fallocate -l ${SWAP_MB}M /swapfile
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
echo "
Swap configurado
"

# Actualizar el sistema, añadir repositorios non-free y multilib
echo "
Actualizando sistema .........................
"
sudo xbps-install -Syu xbps
sudo xbps-install -Sy xmirror void-repo-nonfree void-repo-multilib void-repo-multilib-nonfree
sudo xmirror --set https://repo-fastly.voidlinux.org/
sudo xbps-install -Syu
echo "
Sistema actualizado
"

# Instalar los paquetes necesarios y recomendados
echo "
Instalando escritorio .........................
"
sudo xbps-install -Sy \
    lxqt \
    lxqt-wayland-session \
    kde-plasma \
    labwc \
    sddm \
    xorg-minimal \
    pipewire \
    qt5-wayland \
    qt5-tools \
    qt6-wayland \
    qt6-tools \
    gvfs \
    gvfs-smb \
    mesa-dri \
    NetworkManager \
    network-manager-applet \
    libnotify \
    gtklock \
    chromium \
    bash-completion

# Quitar servicios de red de terminal
sudo sv down dhcpcd wpa_supplicant
sudo rm /var/service/dhcpcd /var/service/wpa_supplicant

# Habilitar servicios para escritorio
sudo ln -s /etc/sv/dbus /var/service/
sudo ln -s /etc/sv/NetworkManager /var/service/
sudo ln -s /etc/sv/sddm /var/service/

# Configurar los lanzadores de sonido
sudo mkdir -p /etc/pipewire/pipewire.conf.d
sudo ln -s /usr/share/examples/wireplumber/10-wireplumber.conf /etc/pipewire/pipewire.conf.d/
sudo ln -s /usr/share/examples/pipewire/20-pipewire-pulse.conf /etc/pipewire/pipewire.conf.d/
sudo ln -s /usr/share/applications/pipewire.desktop /etc/xdg/autostart/

echo "
Escritorio instalado
"

# Instalar guest tools
sudo xbps-install -Sy spice-vdagent && sudo ln -s /etc/sv/spice-vdagentd /var/service/
#sudo xbps-install -Sy virtualbox-ose-guest && sudo ln -s /etc/sv/vboxservice /var/service/
#sudo xbps-install -Sy open-vm-tools && sudo ln -s /etc/sv/vmtoolsd /var/service/

# Instalar driver VA-API según la GPU
#sudo xbps-install -Sy intel-media-driver libva-utils               # Intel Gen8+
#sudo xbps-install -Sy libva-intel-driver libva-utils               # Intel Gen4-7
#sudo xbps-install -Sy mesa-vaapi mesa-vdpau libva-utils            # AMD/Radeon
#sudo xbps-install -Sy nvidia-dkms nvidia-vaapi-driver libva-utils  # NVIDIA

kill $SUDO_KEEP_ALIVE
echo "
Instalación finalizada, puede reiniciar
"
