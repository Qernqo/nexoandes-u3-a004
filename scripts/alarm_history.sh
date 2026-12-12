#!/usr/bin/env bash
# Historial de cambios de estado (StateUpdate) de AlarmHigh/AlarmLow de la política y de las
# alarmas informativas, desde una hora UTC. Fuente de d2 y d6 (demanda) y C24/C33.
#
# Uso: alarm_history.sh <prefijo> <desde_utc>
#   ej.: alarm_history.sh na-u3-c50-a004 2026-12-13T14:00:00Z
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
FROM=${2:?desde_utc requerido}
[ "$(to_epoch "$FROM")" -gt 0 ] || { echo "Fecha no válida: $FROM"; exit 2; }

names=$(aws cloudwatch describe-alarms --alarm-name-prefix "$(policy_alarm_prefix "$PREFIX")" \
  --query 'MetricAlarms[].AlarmName' --output text | tr '\t' ' ')
names="$names $(informative_alarms "$PREFIX")"

OUT="$(evid_dir)/$(stamp)_alarmas.csv"
echo "utc,alarma,tipo,de,a,resumen" > "$OUT"
for n in $names; do
  case "$n" in
    *AlarmHigh*) tipo="AlarmHigh" ;;
    *AlarmLow*) tipo="AlarmLow" ;;
    *) tipo="informativa" ;;
  esac
  aws cloudwatch describe-alarm-history --alarm-name "$n" --history-item-type StateUpdate \
    --start-date "$FROM" --output json \
  | jq -r --arg t "$tipo" '.AlarmHistoryItems[]
      | (.HistoryData | fromjson) as $d
      | [(.Timestamp | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")), .AlarmName, $t,
         $d.oldState.stateValue, $d.newState.stateValue, .HistorySummary] | @csv' >> "$OUT"
done

# Orden cronológico (la cabecera queda primera)
{ head -n 1 "$OUT"; tail -n +2 "$OUT" | sort; } > "$OUT.tmp" && mv "$OUT.tmp" "$OUT"
mask_account < "$OUT" > "$OUT.tmp" && mv "$OUT.tmp" "$OUT"

echo "Historial de alarmas desde $FROM: $OUT"
tail -n +2 "$OUT" | awk -F'","' '{gsub(/"/,"",$1); printf "%s  %-11s %s -> %s  %s\n", $1, $3, $4, $5, $2}'
