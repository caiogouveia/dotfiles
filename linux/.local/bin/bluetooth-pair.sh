#!/usr/bin/env bash
# Pareia, confia e conecta um aparelho: bluetooth-pair.sh <MAC>
# Usado pelo BluetoothMenu do quickshell, que não tem agente de pareamento.
# Tudo numa única sessão do bluetoothctl: o agente existe só enquanto isto roda.
mac=${1^^}
[[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]] || { echo "uso: ${0##*/} <MAC>" >&2; exit 2; }

info() { bluetoothctl info "$mac" 2>/dev/null; }
is() { info | grep -q "$1: yes"; }
fail() { notify-send -t 8000 Bluetooth "$1"; exit 1; }

was_pairable=$(bluetoothctl show | grep -c 'Pairable: yes')

coproc BT { exec timeout 55 bluetoothctl --agent NoInputNoOutput 2>&1; }
btpid=$BT_PID
exec {btin}>&"${BT[1]}" {btout}<&"${BT[0]}"
say() { echo "$*" >&"$btin"; }
cleanup() {
  kill "$btpid" 2>/dev/null
  (( was_pairable )) || timeout 3 bluetoothctl pairable off >/dev/null
}
trap cleanup EXIT

# lê a saída até um dos padrões (regex) ou o prazo; responde às confirmações.
# Lê por caractere porque a pergunta (yes/no) não termina em nova linha.
expect() {
  local re=$1 end=$((SECONDS + $2)) c
  buf=""
  while (( SECONDS < end )); do
    IFS= read -r -N1 -t 1 -u "$btout" c || { kill -0 "$btpid" 2>/dev/null || return 1; continue; }
    printf '%s' "$c"
    buf+=$c
    if [[ $buf == *"(yes/no)"* ]]; then say yes; buf=""; fi
    [[ $buf =~ $re ]] && return 0
  done
  return 1
}

expect 'Agent registered' 4
# precisa ser o agente padrão: se o aparelho inicia a autenticação, o BlueZ
# ignora o agente de quem chamou o pair
say default-agent; expect 'Default agent request' 3
say pairable on;   expect 'pairable on succeeded' 3   # sem isso o vínculo não é salvo
say "cancel-pairing $mac"

# procura o aparelho; se o adaptador travou numa tentativa anterior, religa o rádio
for try in 1 2; do
  say scan on
  expect 'Discovery started|Failed to start discovery' 4
  [[ $buf == *"Discovery started"* ]] && break
  (( try == 2 )) && fail "O adaptador não respondeu. Desconecte e reconecte o adaptador USB."
  [[ -n $(bluetoothctl devices Connected) ]] && fail "O adaptador está ocupado. Desligue e ligue o Bluetooth."
  say power off; expect 'power off' 5; sleep 1
  say power on;  expect 'power on succeeded' 5; sleep 1
done
end=$((SECONDS + 12))
until info | grep -q 'Name:' || (( SECONDS >= end )); do sleep 0.3; done
info | grep -q 'Name:' || fail "Aparelho não encontrado. Coloque-o em modo de pareamento e tente de novo."
say scan off; expect 'Discovery stopped' 3            # parear durante a busca dá "Busy"

say "pair $mac"
expect 'Pairing successful|Failed to pair|AlreadyExists' 20
is Paired || fail "Não foi possível parear. Deixe o aparelho em modo de pareamento e tente de novo."
say "trust $mac"; expect 'trust succeeded' 3
# sempre, mesmo já "Connected": o pair abre só o enlace, e os perfis (áudio do
# fone) só sobem com o connect
say "connect $mac"; expect 'Connection successful|Failed to connect' 12
is Connected || fail "Pareado, mas não conectou."
