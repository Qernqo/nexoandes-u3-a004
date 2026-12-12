#!/usr/bin/env bash
# Observador del proveedor durante los ensayos U3 (cada <intervalo> s, máximo 30):
# capacidad del ASG, instancias (ciclo, salud, versión de LT), destinos del Target Group por
# estado, CPU del grupo (último datapoint de 60 s con su hora), alarmas de la política y
# alarmas informativas, y última actividad del ASG.
#
# Uso: observe_aws.sh <prefijo> <etiqueta> [intervalo_s=15]
#   ej.: observe_aws.sh na-u3-c50-a004 demanda
# Detener con Ctrl+C.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
LABEL=${2:?etiqueta requerida}
INTERVAL=${3:-15}
[ "$INTERVAL" -le 30 ] || { echo "El protocolo exige <= 30 s"; exit 2; }
ASG=$(asg_name "$PREFIX")
PALARM=$(policy_alarm_prefix "$PREFIX")
read -r ALARM_UNHEALTHY ALARM_5XX <<<"$(informative_alarms "$PREFIX")"

TG=$(tg_arn "$PREFIX")
[ "$TG" != "None" ] || { echo "ERROR: no existe $PREFIX-tg"; exit 1; }

OUT="$(evid_dir)/$(stamp)_${LABEL}_aws.csv"
echo "utc,desired,min,max,inservice,pending,terminating,instancias,tg_total,tg_healthy,tg_unhealthy,tg_initial,tg_draining,tg_detalle,cpu_avg,cpu_max,cpu_utc,alarm_high,alarm_low,alarm_unhealthy,alarm_5xx,act_id,act_estado,act_inicio,act_descripcion" > "$OUT"

running=1
trap 'running=0' INT TERM
echo "Registrando en: $OUT (cada ${INTERVAL}s). Ctrl+C para detener."

while [ "$running" -eq 1 ]; do
  t0=$(date +%s)
  now=$(utc)
  asg_json=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0]' --output json 2>/dev/null || echo 'null')
  th_json=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json 2>/dev/null \
    || echo '{"TargetHealthDescriptions":[]}')
  cpu_json=$(aws cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
    --dimensions "Name=AutoScalingGroupName,Value=$ASG" --period 60 --statistics Average Maximum \
    --start-time "$(date -u -d '-6 min' +%Y-%m-%dT%H:%M:%SZ)" --end-time "$now" --output json 2>/dev/null \
    || echo '{"Datapoints":[]}')
  pal_json=$(aws cloudwatch describe-alarms --alarm-name-prefix "$PALARM" \
    --query 'MetricAlarms[].{n:AlarmName,s:StateValue}' --output json 2>/dev/null || echo '[]')
  ial_json=$(aws cloudwatch describe-alarms --alarm-names "$ALARM_UNHEALTHY" "$ALARM_5XX" \
    --query 'MetricAlarms[].{n:AlarmName,s:StateValue}' --output json 2>/dev/null || echo '[]')
  act_json=$(aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --max-items 1 \
    --query 'Activities[0]' --output json 2>/dev/null || echo 'null')

  line=$(jq -nr --arg now "$now" --arg au "$ALARM_UNHEALTHY" --arg a5 "$ALARM_5XX" \
    --argjson g "${asg_json:-null}" --argjson th "$th_json" --argjson cpu "$cpu_json" \
    --argjson pal "$pal_json" --argjson ial "$ial_json" --argjson act "${act_json:-null}" '
    def cnt(s): [$g.Instances[]? | select(.LifecycleState | test(s))] | length;
    def tcnt(s): [$th.TargetHealthDescriptions[] | select(.TargetHealth.State == s)] | length;
    def st(arr; pat): ([arr[] | select(.n | test(pat)) | .s] | first) // "";
    ($cpu.Datapoints | sort_by(.Timestamp) | last) as $p
    | [ $now,
        ($g.DesiredCapacity // ""), ($g.MinSize // ""), ($g.MaxSize // ""),
        cnt("^InService$"), cnt("^Pending"), cnt("^Terminating"),
        ([$g.Instances[]? | "\(.InstanceId):\(.LifecycleState):\(.HealthStatus):lt\(.LaunchTemplate.Version // "-")"] | join(" ")),
        ($th.TargetHealthDescriptions | length), tcnt("healthy"), tcnt("unhealthy"), tcnt("initial"), tcnt("draining"),
        ([$th.TargetHealthDescriptions[] | "\(.Target.Id):\(.TargetHealth.State)"] | join(" ")),
        (if $p then ($p.Average * 100 | round / 100) else "" end),
        (if $p then ($p.Maximum * 100 | round / 100) else "" end),
        (if $p then ($p.Timestamp | sub("\\+00:00$"; "Z")) else "" end),
        st($pal; "AlarmHigh"), st($pal; "AlarmLow"), st($ial; $au), st($ial; $a5),
        ($act.ActivityId // ""), ($act.StatusCode // ""), (($act.StartTime // "") | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")), ($act.Description // "")
      ] | map(tostring) | @csv')
  echo "$line" | mask_account >> "$OUT"
  echo "$line" | mask_account | cut -c1-220

  # Esperar hasta completar el intervalo (sin acumular deriva)
  while [ "$running" -eq 1 ] && [ $(( $(date +%s) - t0 )) -lt "$INTERVAL" ]; do sleep 1; done
done
echo "Observación del proveedor terminada: $OUT"
