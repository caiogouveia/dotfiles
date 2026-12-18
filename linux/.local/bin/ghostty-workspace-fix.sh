#!/usr/bin/env bash
# Contorno: o ghostty (1.4, GTK 4.22) para de desenhar quando seu workspace
# fica escondido e não volta sozinho ao reaparecer — o terminal fica "congelado"
# até a janela ganhar foco de novo. Este ouvinte escuta os eventos do Hyprland
# e, a cada troca de workspace, reaplica o foco na janela ativa se ela for um
# ghostty (o que faz o GTK voltar a renderizar).
#
# Iniciado pelo exec-once do hyprland.conf.

sig="${HYPRLAND_INSTANCE_SIGNATURE:-$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -n 1)}"
sock="$XDG_RUNTIME_DIR/hypr/$sig/.socket2.sock"

refocus() {
    local win
    win="$(hyprctl -j activewindow 2>/dev/null)" || return
    [[ "$(jq -r '.class // empty' <<<"$win")" == com.mitchellh.ghostty ]] || return
    hyprctl dispatch focuswindow "address:$(jq -r .address <<<"$win")" >/dev/null
}

socat -U - "UNIX-CONNECT:$sock" | while IFS= read -r line; do
    case "$line" in
        workspacev2\>\>*|focusedmonv2\>\>*) refocus ;;
    esac
done
