#!/usr/bin/env bash
# Actividades del ASG en una ventana UTC (lanzamientos, terminaciones y su causa).
# Fuente del controlador para d3/d6 (demanda) y t2 (falla).
#
# Uso: activities.sh <prefijo> <desde_utc> [hasta_utc=ahora]
#   ej.: activities.sh na-u3-c50-a004 2026-12-13T14:00:00Z
# Salida: evidencias/<fecha>_activities.csv y tabla en pantalla.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
FROM=${2:?desde_utc requerido (ej. 2026-12-13T14:00:00Z)}
TO=${3:-$(utc)}
ASG=$(asg_name "$PREFIX")
from_e=$(to_epoch "$FROM"); to_e=$(to_epoch "$TO")
if [ "$from_e" -le 0 ] || [ "$to_e" -le 0 ]; then echo "Fechas no válidas: $FROM / $TO"; exit 2; fi

OUT="$(evid_dir)/$(stamp)_activities.csv"
json=$(aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --output json)

sel=$(jq --argjson f "$from_e" --argjson t "$to_e" '
  [.Activities[]
   | . + {s: (.StartTime | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601)}
   | select(.s >= $f and .s <= $t)]
  | sort_by(.s)' <<<"$json")

{
  echo "actividad_id,inicio_utc,fin_utc,estado,progreso,descripcion,causa"
  jq -r '.[] | [.ActivityId, (.StartTime | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")),
                ((.EndTime // "") | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")),
                .StatusCode, (.Progress | tostring), .Description, (.Cause // "")] | @csv' <<<"$sel"
} | mask_account > "$OUT"

echo "Actividades del ASG $ASG entre $FROM y $TO: $(jq length <<<"$sel")"
jq -r '.[] | "\(.StartTime | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z"))  \(.StatusCode | .[0:12])  \(.Description)\n    causa: \(.Cause // "-" | .[0:300])"' <<<"$sel" | mask_account
echo "Registro: $OUT"
