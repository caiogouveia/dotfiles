#!/usr/bin/env bash
# Capturas de tela no estilo macOS (grim + slurp + wl-copy + swappy)
#
# Uso: screenshot.sh <screen|area|options> [clip]
#   screen        tela inteira (monitor sob o cursor)  -> Cmd+Shift+3
#   area          região ou janela (clique numa janela  -> Cmd+Shift+4
#                 para capturá-la inteira, ou arraste
#                 para selecionar uma região)
#   options       região aberta no swappy para anotar   -> Cmd+Shift+5
#   clip          só copia para o clipboard (sem salvar) -> + Ctrl
#                 (sem 'clip' salva o arquivo E copia)

set -euo pipefail

mode="${1:-area}"
dest="${2:-file}"

dir="$HOME/Imagens/Capturas de tela"
mkdir -p "$dir"
file="$dir/Captura de Tela $(date '+%Y-%m-%d às %H.%M.%S').png"

# Retângulos das janelas visíveis (workspaces ativos de todos os monitores),
# no formato do slurp: "x,y wxh"
window_boxes() {
    local ws
    ws="$(hyprctl monitors -j | jq '[.[].activeWorkspace.id]')"
    hyprctl clients -j | jq -r --argjson ws "$ws" '
        .[] | select(.mapped and (.hidden | not))
            | select(.workspace.id as $w | $ws | index($w))
            | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"'
}

case "$mode" in
    screen)
        output="$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')"
        args=(-o "$output")
        ;;
    area)
        geom="$(window_boxes | slurp)" || exit 0   # Esc cancela
        args=(-g "$geom")
        ;;
    options)
        geom="$(window_boxes | slurp)" || exit 0
        grim -g "$geom" - | swappy -f -
        exit 0
        ;;
    *)
        echo "modo inválido: $mode" >&2
        exit 1
        ;;
esac

if [[ "$dest" == clip ]]; then
    grim "${args[@]}" - | wl-copy --type image/png
    notify-send -a Captura -i camera-photo "Captura de tela" "Copiada para a área de transferência"
else
    grim "${args[@]}" "$file"
    # também copia, para colar direto (ex.: Ctrl+V no Claude Code)
    wl-copy --type image/png < "$file"
    notify-send -a Captura -i "$file" "Captura de tela" "$(basename "$file") — copiada"
fi
