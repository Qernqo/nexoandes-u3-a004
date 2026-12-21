#!/usr/bin/env bash
# shellcheck disable=SC2016  # consultas JMESPath con literales `...` intencionales
# Espera por API (sin HTTP: el ALB solo admite la IP del operador) a que el grupo del Portal quede
# estable tras el apply:
#   - miembros del ASG = capacidad deseada, todos InService y Healthy;
#   - destinos del Target Group: todos healthy, tantos como la capacidad deseada,
#     y todos miembros del grupo (destinos ⊆ grupo).
# Si vence el plazo, muestra el final del console output de las instancias que no llegaron a
# healthy: en el Portal 0.1.2 el bootstrap termina con error si /health no responde en 30 s.
#
# Uso: wait_stable.sh <prefijo> [timeout_s=1200]     ej.: wait_stable.sh na-u3-c50-a004
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido (ej. na-u3-c50-a004)}
TIMEOUT=${2:-1200}
INTERVAL=15
ASG=$(asg_name "$PREFIX")   # dinámico: <prefijo>-asg o <prefijo>-asg-<release> (ASG_NAME para fijarlo)

TG=$(tg_arn "$PREFIX")
[ "$TG" != "None" ] || { echo "ERROR: no existe el Target Group $PREFIX-tg"; exit 1; }

deadline=$(( $(date +%s) + TIMEOUT ))
echo "[$(utc)] Espera de estabilidad | ASG $ASG | Target Group $PREFIX-tg | plazo ${TIMEOUT}s"

while :; do
  asg_json=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0]' --output json)
  [ "$asg_json" != "null" ] || { echo "ERROR: no existe el ASG $ASG"; exit 1; }
  desired=$(jq -r '.DesiredCapacity' <<<"$asg_json")
  members=$(jq -r '.Instances | length' <<<"$asg_json")
  ok_members=$(jq -r '[.Instances[] | select(.LifecycleState=="InService" and .HealthStatus=="Healthy")] | length' <<<"$asg_json")
  member_ids=$(jq -r '[.Instances[].InstanceId] | sort | join(" ")' <<<"$asg_json")
  detail=$(jq -r '[.Instances[] | "\(.InstanceId):\(.LifecycleState):\(.HealthStatus)"] | join(" ")' <<<"$asg_json")

  th_json=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json)
  t_total=$(jq '.TargetHealthDescriptions | length' <<<"$th_json")
  t_healthy=$(jq '[.TargetHealthDescriptions[] | select(.TargetHealth.State=="healthy")] | length' <<<"$th_json")
  t_detail=$(jq -r '[.TargetHealthDescriptions[] | "\(.Target.Id):\(.TargetHealth.State)"] | join(" ")' <<<"$th_json")
  # Destinos que no pertenecen al grupo (deben ser 0)
  outside=$(jq -r --arg m "$member_ids" '[.TargetHealthDescriptions[].Target.Id | select(. as $id | ($m | split(" ") | index($id)) | not)] | length' <<<"$th_json")

  echo "[$(utc)] deseada=$desired miembros=$members InService+Healthy=$ok_members | destinos total=$t_total healthy=$t_healthy fuera_del_grupo=$outside"
  echo "         ASG: ${detail:--} | TG: ${t_detail:--}"

  if [ "$desired" -gt 0 ] && [ "$members" -eq "$desired" ] && [ "$ok_members" -eq "$desired" ] \
     && [ "$t_total" -eq "$desired" ] && [ "$t_healthy" -eq "$desired" ] && [ "$outside" -eq 0 ]; then
    echo "[$(utc)] ESTABLE: $desired instancias InService/Healthy y $t_healthy destinos healthy del grupo."
    exit 0
  fi

  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "[$(utc)] NO ESTABLE tras ${TIMEOUT}s. Console output de las instancias que no están healthy en el TG:"
    for id in $member_ids; do
      state=$(jq -r --arg id "$id" '.TargetHealthDescriptions[] | select(.Target.Id==$id) | .TargetHealth.State' <<<"$th_json")
      if [ "$state" != "healthy" ]; then
        echo "----- $id (destino: ${state:-no registrado}) · últimas 40 líneas -----"
        aws ec2 get-console-output --instance-id "$id" --latest --output text --query Output 2>&1 \
          | tail -n 40 | mask_account || true
      fi
    done
    echo "Revisar cloud-init (apt/PyPI, salida a Internet, token, perfil). No reemplazar el ASG en bucle."
    exit 1
  fi
  sleep "$INTERVAL"
done
