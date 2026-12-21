#!/usr/bin/env bash
# Observador del proveedor (cada <intervalo> s, máximo 30) para la actualización y los ensayos:
#   - grupos: cada ASG <prefijo>-asg / <prefijo>-asg-* presente en la muestra (nombre:deseada:inservice:healthy);
#   - capacidad agregada de todos los grupos (deseada, InService, Pending, Terminating) y mín/máx del más reciente;
#   - instancias (id:ciclo:salud:ltN) y detalle por grupo (id:grupo:ciclo:salud:ltN);
#   - destinos del Target Group por estado y grupo al que pertenece cada ID (id:estado:grupo);
#   - CPU del grupo más reciente (último datapoint de 60 s con su hora), alarmas de su política,
#     alarmas informativas y última actividad de cualquiera de los grupos.
# Los grupos se resuelven en cada muestra: el reemplazo crea uno y retira otro mientras se observa.
#
# Uso: observe_aws.sh <prefijo> <etiqueta> [intervalo_s=15]
#   ej.: observe_aws.sh na-u3-c50-a004 actualizacion
# Detener con Ctrl+C.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
LABEL=${2:?etiqueta requerida}
INTERVAL=${3:-15}
[ "$INTERVAL" -le 30 ] || { echo "El protocolo exige <= 30 s"; exit 2; }
read -r ALARM_UNHEALTHY ALARM_5XX <<<"$(informative_alarms "$PREFIX")"

TG=$(tg_arn "$PREFIX")
[ "$TG" != "None" ] || { echo "ERROR: no existe $PREFIX-tg"; exit 1; }

OUT="$(evid_dir)/$(stamp)_${LABEL}_aws.csv"
echo "utc,grupos,desired,min,max,inservice,pending,terminating,instancias,tg_total,tg_healthy,tg_unhealthy,tg_initial,tg_draining,tg_detalle,cpu_avg,cpu_max,cpu_utc,alarm_high,alarm_low,alarm_unhealthy,alarm_5xx,act_id,act_estado,act_inicio,act_descripcion,instancias_grupo,tg_grupo" > "$OUT"

running=1
trap 'running=0' INT TERM
echo "Registrando en: $OUT (cada ${INTERVAL}s). Ctrl+C para detener."

while [ "$running" -eq 1 ]; do
  t0=$(date +%s)
  now=$(utc)
  mapfile -t GROUPS_NOW < <(asg_names "$PREFIX")
  if [ "${#GROUPS_NOW[@]}" -gt 0 ]; then
    asg_json=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "${GROUPS_NOW[@]}" \
      --query 'AutoScalingGroups' --output json 2>/dev/null || echo '[]')
    LATEST=${GROUPS_NOW[-1]}
  else
    asg_json='[]'
    LATEST="$PREFIX-asg"
  fi
  th_json=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json 2>/dev/null \
    || echo '{"TargetHealthDescriptions":[]}')
  cpu_json=$(aws cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
    --dimensions "Name=AutoScalingGroupName,Value=$LATEST" --period 60 --statistics Average Maximum \
    --start-time "$(date -u -d '-6 min' +%Y-%m-%dT%H:%M:%SZ)" --end-time "$now" --output json 2>/dev/null \
    || echo '{"Datapoints":[]}')
  pal_json=$(aws cloudwatch describe-alarms --alarm-name-prefix "$(policy_alarm_prefix "$PREFIX" "$LATEST")" \
    --query 'MetricAlarms[].{n:AlarmName,s:StateValue}' --output json 2>/dev/null || echo '[]')
  ial_json=$(aws cloudwatch describe-alarms --alarm-names "$ALARM_UNHEALTHY" "$ALARM_5XX" \
    --query 'MetricAlarms[].{n:AlarmName,s:StateValue}' --output json 2>/dev/null || echo '[]')
  act_json='null'
  for g in "${GROUPS_NOW[@]}"; do
    a=$(aws autoscaling describe-scaling-activities --auto-scaling-group-name "$g" --max-items 1 \
      --query 'Activities[0]' --output json 2>/dev/null || echo 'null')
    act_json=$(jq -n --argjson x "$act_json" --argjson y "${a:-null}" \
      'if $x == null then $y elif $y == null then $x elif ($y.StartTime > $x.StartTime) then $y else $x end')
  done

  line=$(jq -nr --arg now "$now" --arg au "$ALARM_UNHEALTHY" --arg a5 "$ALARM_5XX" \
    --arg pfx "$PREFIX-" --arg latest "$LATEST" \
    --argjson gs "${asg_json:-[]}" --argjson th "$th_json" --argjson cpu "$cpu_json" \
    --argjson pal "$pal_json" --argjson ial "$ial_json" --argjson act "${act_json:-null}" '
    def short(n): n | ltrimstr($pfx);
    def cnt(s): [$gs[].Instances[]? | select(.LifecycleState | test(s))] | length;
    def tcnt(s): [$th.TargetHealthDescriptions[] | select(.TargetHealth.State == s)] | length;
    def st(arr; pat): ([arr[] | select(.n | test(pat)) | .s] | first) // "";
    ([$gs[] | . as $g | $g.Instances[]? | {key: .InstanceId, value: short($g.AutoScalingGroupName)}] | from_entries) as $owner
    | ([$gs[] | select(.AutoScalingGroupName == $latest)] | first) as $lg
    | ($cpu.Datapoints | sort_by(.Timestamp) | last) as $p
    | [ $now,
        ([$gs[] | . as $g | ($th.TargetHealthDescriptions | map(select(.TargetHealth.State == "healthy" and ($owner[.Target.Id] // "") == short($g.AutoScalingGroupName))) | length) as $h
          | "\(short(.AutoScalingGroupName)):\(.DesiredCapacity):\([.Instances[]? | select(.LifecycleState == "InService")] | length):\($h)"] | join(" ")),
        ([$gs[].DesiredCapacity] | add // ""), ($lg.MinSize // ""), ($lg.MaxSize // ""),
        cnt("^InService$"), cnt("^Pending"), cnt("^Terminating"),
        ([$gs[].Instances[]? | "\(.InstanceId):\(.LifecycleState):\(.HealthStatus):lt\(.LaunchTemplate.Version // "-")"] | join(" ")),
        ($th.TargetHealthDescriptions | length), tcnt("healthy"), tcnt("unhealthy"), tcnt("initial"), tcnt("draining"),
        ([$th.TargetHealthDescriptions[] | "\(.Target.Id):\(.TargetHealth.State)"] | join(" ")),
        (if $p then ($p.Average * 100 | round / 100) else "" end),
        (if $p then ($p.Maximum * 100 | round / 100) else "" end),
        (if $p then ($p.Timestamp | sub("\\+00:00$"; "Z")) else "" end),
        st($pal; "AlarmHigh"), st($pal; "AlarmLow"), st($ial; $au), st($ial; $a5),
        ($act.ActivityId // ""), ($act.StatusCode // ""), (($act.StartTime // "") | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")), ($act.Description // ""),
        ([$gs[] | . as $g | .Instances[]? | "\(.InstanceId):\(short($g.AutoScalingGroupName)):\(.LifecycleState):\(.HealthStatus):lt\(.LaunchTemplate.Version // "-")"] | join(" ")),
        ([$th.TargetHealthDescriptions[] | "\(.Target.Id):\(.TargetHealth.State):\($owner[.Target.Id] // "fuera")"] | join(" "))
      ] | map(tostring) | @csv')
  # Una interrupción (Ctrl+C/TERM) corta también las consultas en curso: esa muestra queda
  # incompleta y no se registra (un dato ausente no se escribe como cero ni como vacío).
  [ "$running" -eq 1 ] || break
  echo "$line" | mask_account >> "$OUT"
  echo "$line" | mask_account | cut -c1-220

  # Esperar hasta completar el intervalo (sin acumular deriva)
  while [ "$running" -eq 1 ] && [ $(( $(date +%s) - t0 )) -lt "$INTERVAL" ]; do sleep 1; done
done
echo "Observación del proveedor terminada: $OUT"
