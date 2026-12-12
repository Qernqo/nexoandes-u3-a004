#!/usr/bin/env bash
# Exporta métricas CloudWatch (periodo 60 s) de una ventana UTC a CSV, minuto a minuto.
# Una métrica sin punto en un minuto queda VACÍA y se lista en la columna sin_dato
# (no se rellena con 0: «sin datos» no equivale a 0 % ni a saludable).
#
# Uso: metrics_export.sh <prefijo> <desde_utc> <hasta_utc>
#   ej.: metrics_export.sh na-u3-c50-a004 2026-12-13T14:00:00Z 2026-12-13T14:45:00Z
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
FROM=${2:?desde_utc requerido}
TO=${3:?hasta_utc requerido}
ASG=$(asg_name "$PREFIX")
from_e=$(to_epoch "$FROM"); to_e=$(to_epoch "$TO")
if [ "$from_e" -le 0 ] || [ "$to_e" -le "$from_e" ]; then echo "Ventana no válida: $FROM / $TO"; exit 2; fi
from_e=$(( from_e / 60 * 60 )); to_e=$(( to_e / 60 * 60 ))

TGA=$(tg_arn "$PREFIX"); LBA=$(alb_arn "$PREFIX")
TG_DIM=""; LB_DIM=""
if [ "$TGA" != "None" ] && [ "$LBA" != "None" ]; then
  TG_DIM=$(arn_suffix_tg "$TGA"); LB_DIM=$(arn_suffix_lb "$LBA")
fi

q() { # id namespace metric stat dims_json
  jq -nc --arg id "$1" --arg ns "$2" --arg m "$3" --arg s "$4" --argjson d "$5" \
    '{Id: $id, ReturnData: true, MetricStat: {Metric: {Namespace: $ns, MetricName: $m, Dimensions: $d}, Period: 60, Stat: $s}}'
}
ASG_D=$(jq -nc --arg a "$ASG" '[{Name: "AutoScalingGroupName", Value: $a}]')
queries=("$(q cpu_avg AWS/EC2 CPUUtilization Average "$ASG_D")"
         "$(q cpu_max AWS/EC2 CPUUtilization Maximum "$ASG_D")"
         "$(q desired AWS/AutoScaling GroupDesiredCapacity Maximum "$ASG_D")"
         "$(q inservice AWS/AutoScaling GroupInServiceInstances Maximum "$ASG_D")")
if [ -n "$TG_DIM" ]; then
  ELB_D=$(jq -nc --arg t "$TG_DIM" --arg l "$LB_DIM" '[{Name: "TargetGroup", Value: $t}, {Name: "LoadBalancer", Value: $l}]')
  queries+=("$(q healthy AWS/ApplicationELB HealthyHostCount Minimum "$ELB_D")"
            "$(q unhealthy AWS/ApplicationELB UnHealthyHostCount Maximum "$ELB_D")"
            "$(q target_5xx AWS/ApplicationELB HTTPCode_Target_5XX_Count Sum "$ELB_D")")
fi
QFILE=$(mktemp); printf '%s\n' "${queries[@]}" | jq -s . > "$QFILE"

res=$(aws cloudwatch get-metric-data --metric-data-queries "file://$QFILE" \
  --start-time "$(date -u -d "@$from_e" +%Y-%m-%dT%H:%M:%SZ)" \
  --end-time "$(date -u -d "@$(( to_e + 60 ))" +%Y-%m-%dT%H:%M:%SZ)" \
  --scan-by TimestampAscending --output json)
rm -f "$QFILE"

OUT="$(evid_dir)/$(stamp)_metricas.csv"
jq -r --argjson f "$from_e" --argjson t "$to_e" '
  def ep: sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601;
  ["cpu_avg","cpu_max","desired","inservice","healthy","unhealthy","target_5xx"] as $cols
  | (reduce .MetricDataResults[] as $r ({};
       .[$r.Id] = (reduce range(0; $r.Timestamps | length) as $i ({};
         .[($r.Timestamps[$i] | ep | tostring)] = $r.Values[$i])))) as $m
  | ($cols | join(",")) as $h
  | "utc,\($h),sin_dato",
    (range($f; $t + 60; 60) as $ts
     | [$cols[] | $m[.][$ts | tostring]] as $v
     | [($ts | todate)] + ($v | map(if . == null then "" else ((. * 100 | round) / 100 | tostring) end))
       + [([range(0; $cols | length) | select($v[.] == null) | $cols[.]] | join(" "))]
     | @csv)' <<<"$res" > "$OUT"

echo "Métricas ($(((to_e - from_e) / 60 + 1)) minutos) de $ASG: $OUT"
[ -n "$TG_DIM" ] || echo "Aviso: sin Target Group/ALB; se omiten las métricas de AWS/ApplicationELB."
column -s, -t < "$OUT" 2>/dev/null | head -n 40 || head -n 40 "$OUT"
