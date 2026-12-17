#!/usr/bin/env bash
# Módulo custom do waybar para o Tailscale.
#   sem argumento -> imprime JSON (text/tooltip/class) uma vez
#   watch         -> loop para o waybar (imprime a cada mudança)
#   menu          -> menu (fuzzel): ativar/desativar, exit node, copiar IPs/DNS
#   toggle        -> liga/desliga direto
#   copy <txt>    -> copia pro clipboard
#   exit-node [h] -> define exit node (vazio = nenhum)
# O menu da barra é o Quickshell (TailscaleMenu.qml), que chama estes subcomandos.
#
# Sem operator configurado os comandos pedem senha via pkexec.
# Para não pedir senha: sudo tailscale set --operator=$USER

ICON_ON="󰕥"   # nf-md-shield_check
ICON_OFF="󰦞"  # nf-md-shield_off
# o ícone vem de fallback da Iosevka e fica desalinhado; força a Nerd Font
icon() { printf "<span font_family='JetBrainsMono Nerd Font' size='120%%' rise='-1pt'>%s</span>" "$1"; }
SEP="────────────────────────"

# o waybar 0.15 trava ~30s ao receber SIGRTMIN (loop de waitpid), então nada de sinal:
# o módulo roda em modo "watch" e percebe a mudança sozinho.
refresh() { :; }

# roda tailscale; se negar acesso, tenta via pkexec
ts() {
    local out
    if out=$(tailscale "$@" 2>&1); then
        return 0
    elif grep -qi "access denied" <<<"$out"; then
        pkexec tailscale "$@" || { notify-send -u critical "Tailscale" "Falha: tailscale $*"; return 1; }
    else
        notify-send -u critical "Tailscale" "$out"
        return 1
    fi
}

fmenu() { # fmenu <prompt> <entradas>
    local n; n=$(wc -l <<<"$2"); (( n > 15 )) && n=15
    printf '%s\n' "$2" | fuzzel --dmenu --prompt "$1" --lines="$n" --width=55
}

state() { tailscale status --json 2>/dev/null | jq -r '.BackendState // "Stopped"'; }

# espera o BackendState sair de $1 (até ~6s), atualizando a barra no caminho
wait_change() {
    for _ in $(seq 20); do
        refresh
        [[ $(state) != "$1" && $(state) != "Starting" ]] && break
        sleep 0.3
    done
    refresh
}

toggle() {
    local before; before=$(state)
    if [[ $before == "Running" ]]; then
        ts down && notify-send -t 2000 "Tailscale" "Desativado"
    else
        ts up && notify-send -t 2000 "Tailscale" "Ativado"
    fi
    wait_change "$before"
}

exit_node_menu() {
    local opts sel name
    opts=$(tailscale status --json | jq -r '
        [.Peer // {} | .[] | select(.ExitNodeOption)]
        | sort_by(.Online | not)[]
        | (if .ExitNode then "✔" elif .Online then "●" else "○" end) + " " + .HostName')
    sel=$(fmenu "Exit node: " "✕ Nenhum"$'\n'"$opts") || return
    [[ -z $sel ]] && return
    if [[ $sel == "✕ Nenhum" ]]; then
        ts set --exit-node= && notify-send -t 2000 "Tailscale" "Exit node desativado"
    else
        name=${sel#* }
        ts set --exit-node="$name" && notify-send -t 2000 "Tailscale" "Exit node: $name"
    fi
    refresh
}

menu() {
    pkill -x fuzzel && return
    local status state entries sel value
    status=$(tailscale status --json 2>/dev/null)
    state=$(jq -r '.BackendState // "Stopped"' <<<"$status" 2>/dev/null)

    if [[ $state != "Running" ]]; then
        sel=$(fmenu "Tailscale: " "$ICON_OFF  Desativado"$'\n'"$SEP"$'\n'"$ICON_ON  Ativar Tailscale")
        [[ $sel == *"Ativar Tailscale" ]] && toggle
        return
    fi

    entries=$(jq -r --arg sep "$SEP" --arg on "$ICON_ON" --arg off "$ICON_OFF" '
        def strip: rtrimstr(".");
        ([.Peer // {} | .[]]) as $peers
        | ($peers | map(select(.ExitNode)) | first | .HostName // "nenhum") as $exit
        | "\($on)  Ativo — \(.Self.HostName)",
          $sep,
          "\($off)  Desativar Tailscale",
          (if ($peers | any(.ExitNodeOption)) then "󰩟  Exit node: \($exit)" else empty end),
          $sep,
          "★ \(.Self.HostName)  \(.Self.TailscaleIPs[]?)",
          "★ \(.Self.HostName)  \(.Self.DNSName | strip)",
          ( $peers | sort_by(.Online | not)[]
            | (if .Online then "●" else "○" end) as $m
            | "\($m) \(.HostName)  \(.TailscaleIPs[0]? // empty)",
              "\($m) \(.HostName)  \(.DNSName | strip)" )
    ' <<<"$status")

    sel=$(fmenu "Tailscale: " "$entries")
    case "$sel" in
        ""|"$SEP"|*"Ativo — "*|*"Desativado") ;;
        *"Desativar Tailscale") toggle ;;
        *"Exit node:"*) exit_node_menu ;;
        *)
            value=${sel##* }
            printf '%s' "$value" | wl-copy && notify-send -t 2000 "Tailscale" "$value copiado"
            ;;
    esac
}

case "$1" in
    watch)
        # processo contínuo para o waybar: imprime só quando o estado muda
        last=""
        while :; do
            cur=$("$0")
            [[ $cur != "$last" ]] && { printf '%s\n' "$cur"; last=$cur; }
            sleep 1
        done ;;
    menu)   menu;   exit 0 ;;   # fallback fuzzel
    toggle) toggle; exit 0 ;;
    copy)   printf '%s' "$2" | wl-copy && notify-send -t 2000 "Tailscale" "$2 copiado"; exit 0 ;;
    exit-node)
        if [[ -z $2 ]]; then
            ts set --exit-node= && notify-send -t 2000 "Tailscale" "Exit node desativado"
        else
            ts set --exit-node="$2" && notify-send -t 2000 "Tailscale" "Exit node: $2"
        fi
        wait_change "__none__"; exit 0 ;;
esac

status=$(tailscale status --json 2>/dev/null)

if [[ -z $status ]]; then
    jq -cn --arg i "$(icon "$ICON_OFF")" '{text: "\($i)", tooltip: "tailscaled não está rodando", class: "stopped"}'
    exit 0
fi

state=$(jq -r '.BackendState' <<<"$status")

if [[ $state != "Running" ]]; then
    jq -cn --arg i "$(icon "$ICON_OFF")" --arg s "$state" \
        '{text: "\($i)", tooltip: "Tailscale: \($s)\nClique para abrir o menu", class: "disconnected"}'
    exit 0
fi

jq -c --arg i "$(icon "$ICON_ON")" '
    def esc: gsub("&";"&amp;") | gsub("<";"&lt;") | gsub(">";"&gt;");
    ([.Peer // {} | .[]]) as $peers
    | ($peers | map(select(.Online)) | length + 1) as $online   # +1 = esta máquina
    | ($peers | map(select(.ExitNode)) | first) as $exit
    | {
        text: (if $exit then "\($i)   \($exit.HostName | esc)" else "\($i)   \($online)" end),
        class: (if $exit then "exitnode" else "connected" end),
        tooltip: (
            "<b>\(.Self.HostName)</b>  \(.Self.TailscaleIPs[0])\n"
            + "tailnet: \(.CurrentTailnet.Name // "-")\n"
            + (if $exit then "exit node: \($exit.HostName)\n" else "" end)
            + "\ndevices (\($online)/\($peers | length + 1) online):\n"
            + ($peers
                | sort_by(.Online | not)
                | map((if .Online then "● " else "○ " end) + (.HostName | esc) + "  " + (.TailscaleIPs[0] // ""))
                | join("\n"))
            + "\n\nclique: menu · direito: ligar/desligar"
        )
    }
' <<<"$status"
