#!/usr/bin/env bash
# Bloqueia a tela.
#   hyprlock (preferido): ~/.config/hypr/hyprlock.conf
#   swaylock (fallback):  ~/.config/swaylock/config
set -u

# Já bloqueado? não abre outro
pgrep -x hyprlock >/dev/null && exit 0
pgrep -x swaylock >/dev/null && exit 0

if command -v hyprlock >/dev/null; then
    # hyprlock não tem modo daemon: roda em segundo plano e espera o
    # bloqueio entrar (importante no before-sleep do swayidle)
    setsid -f hyprlock "$@" >/dev/null 2>&1
    sleep 1
else
    exec swaylock "$@"
fi
