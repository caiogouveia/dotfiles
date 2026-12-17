#!/usr/bin/env zsh

# Abre o popup do Quickshell (PowerMenu.qml); se ele não estiver rodando,
# cai no menu do fuzzel abaixo.
qs -p ~/.config/quickshell ipc call power toggle 2>/dev/null && exit 0

# Opções do menu
lock="  Bloquear"
logout="󰗽  Sair"
reload="  Recarregar Hyprland"
waybar_reload="  Recarregar Waybar"
reboot="  Reiniciar"
shutdown="  Desligar"

# Mostra o menu via fuzzel
selected=$(echo -e "$lock\n$logout\n$reload\n$waybar_reload\n$reboot\n$shutdown" | fuzzel --dmenu \
    --prompt "Power Menu: " \
    --lines=6 \
    --width=25)

# Executa a ação baseada na escolha
case "$selected" in
    "$lock")
        hyprlock
        ;;
    "$logout")
        hyprctl dispatch exit
        ;;
    "$reload")
        hyprctl reload
        ;;
    "$waybar_reload")
        killall waybar
        waybar & disown
        ;;
    "$reboot")
        systemctl reboot
        ;;
    "$shutdown")
        systemctl poweroff
        ;;
esac
