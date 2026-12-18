#!/usr/bin/env zsh

# No Hyprland: garante a assinatura atual e descarta variáveis de um sway antigo.
# No sway: não define a do Hyprland (a barra usa isso para saber onde está).
if pgrep -x Hyprland >/dev/null; then
    export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/1000/hypr | head -n 1)
    unset SWAYSOCK
else
    unset HYPRLAND_INSTANCE_SIGNATURE
fi

# Inicia o Quickshell (bar + sidebar) apontando para o diretorio unificado
quickshell -p ~/.config/quickshell
