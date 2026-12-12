#!/usr/bin/env bash
# Espera a que la instancia afectada por la falla ya no figure en el ASG NI en el Target Group
# (en cualquier estado, incluido draining). Es la condición de cierre del Portal 0.1.2 (t6).
#
# Uso: wait_removed.sh <prefijo> <instance-id> [timeout_s=900]
#   ej.: wait_removed.sh na-u3-c50-a004 i-0123456789abcdef0
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
ID=${2:?instance-id requerido (i-...)}
TIMEOUT=${3:-900}
ASG=$(asg_name "$PREFIX")
TG=$(tg_arn "$PREFIX")
[ "$TG" != "None" ] || { echo "ERROR: no existe $PREFIX-tg"; exit 1; }

deadline=$(( $(date +%s) + TIMEOUT ))
echo "[$(utc)] Esperando retiro de $ID del ASG $ASG y del Target Group (plazo ${TIMEOUT}s)"
while :; do
  in_asg=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --output json \
    | jq -r --arg id "$ID" '[.AutoScalingGroups[0].Instances[]? | select(.InstanceId == $id) | "\(.LifecycleState)/\(.HealthStatus)"] | first // ""')
  in_tg=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json \
    | jq -r --arg id "$ID" '[.TargetHealthDescriptions[] | select(.Target.Id == $id) | .TargetHealth.State] | first // ""')
  now=$(utc)
  echo "[$now] ASG: ${in_asg:-ausente} | TG: ${in_tg:-ausente}"
  if [ -z "$in_asg" ] && [ -z "$in_tg" ]; then
    echo "t6=$now  ($ID ausente del ASG y del Target Group)"
    exit 0
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "[$now] Plazo vencido: $ID sigue presente. No cerrar el ensayo; revisar actividad del ASG."
    exit 1
  fi
  sleep 15
done
