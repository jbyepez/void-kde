#!/bin/bash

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
