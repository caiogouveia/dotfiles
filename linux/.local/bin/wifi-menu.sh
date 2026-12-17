#!/usr/bin/env bash
# Ações do popup de Wi-Fi (WifiMenu.qml) via NetworkManager.
#   connect <ssid>   -> conecta (usa conexão salva se existir; senha vem em $WIFI_PSK)
#   disconnect       -> desconecta a interface wifi
#   radio on|off     -> liga/desliga o Wi-Fi
#   rescan           -> procura redes
#   status           -> dump para o QML (seções separadas por "##")

dev=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="wifi"{print $1; exit}')

case "$1" in
    connect)
        ssid=$2
        if nmcli -t -f NAME connection show | grep -Fxq -- "$ssid"; then
            out=$(nmcli connection up id "$ssid" 2>&1)
        elif [[ -n $WIFI_PSK ]]; then
            # senha pelo stdin (--ask) pra não aparecer na lista de processos
            out=$(printf '%s\n' "$WIFI_PSK" | nmcli --ask device wifi connect "$ssid" ifname "$dev" 2>&1)
        else
            out=$(nmcli device wifi connect "$ssid" ifname "$dev" 2>&1)
        fi
        if [[ $? -eq 0 ]]; then
            notify-send -t 2500 "Wi-Fi" "Conectado a $ssid"
        else
            notify-send -u critical "Wi-Fi" "Falha ao conectar em $ssid\n${out##*Error: }"
        fi
        ;;
    disconnect)
        nmcli device disconnect "$dev" >/dev/null && notify-send -t 2000 "Wi-Fi" "Desconectado" ;;
    radio)
        nmcli radio wifi "$2" && notify-send -t 2000 "Wi-Fi" "Wi-Fi $([[ $2 == on ]] && echo ligado || echo desligado)" ;;
    rescan)
        nmcli device wifi rescan ifname "$dev" 2>/dev/null ;;
    status)
        echo "##radio";  nmcli radio wifi
        echo "##dev";    echo "$dev"
        echo "##info";   nmcli -t -g GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,GENERAL.HWADDR device show "$dev" 2>/dev/null
        echo "##saved";  nmcli -t -f NAME,TYPE connection show | awk -F: '$NF=="802-11-wireless"{sub(/:[^:]*$/,""); print}'
        echo "##list";   nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID device wifi list ifname "$dev" --rescan no 2>/dev/null
        ;;
esac
