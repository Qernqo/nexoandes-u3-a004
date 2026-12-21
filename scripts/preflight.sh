#!/usr/bin/env bash
# shellcheck disable=SC2016  # consultas JMESPath con literales `...` intencionales
# Comprobación previa a CADA ensayo (README 0.1.2, «Seis instancias y comprobaciones previas»).
# Imprime GO / NO-GO y guarda evidencias/<fecha>_preflight_<etiqueta>.txt (cuenta enmascarada).
#
# Uso: preflight.sh <prefijo> [etiqueta=ensayo]
#   ej.: preflight.sh na-u3-c50-a004 demanda
# Variables opcionales: RESERVE (reserva de reemplazo, por defecto la de terraform.tfvars o 2),
#                       SESSION_MIN (minutos de sesión restantes; si falta, se pregunta).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido (ej. na-u3-c50-a004)}
LABEL=${2:-ensayo}
ASG=$(asg_name "$PREFIX")
# Todos los grupos del Portal (<prefijo>-asg y <prefijo>-asg-*): sus instancias son propias, no ajenas.
OWN_GROUPS=$(asg_names "$PREFIX" | jq -R . | jq -sc .)
LIMIT=6
TFVARS="$(dirname "$0")/../terraform/terraform.tfvars"
RESERVE=${RESERVE:-$(sed -nE 's/^replacement_reserve *= *([0-9]+).*/\1/p' "$TFVARS" 2>/dev/null)}
RESERVE=${RESERVE:-2}
OUT="$(evid_dir)/$(stamp)_preflight_${LABEL}.txt"

if [ -z "${SESSION_MIN:-}" ]; then
  read -r -p "Minutos restantes de la sesión del Learner Lab (ver temporizador): " SESSION_MIN
fi
[[ "${SESSION_MIN:-}" =~ ^[0-9]+$ ]] || SESSION_MIN=0

nogo=()
fail() { nogo+=("$1"); echo "  ✗ $1"; }
ok() { echo "  ✓ $1"; }

{
  echo "PREFLIGHT $LABEL | prefijo $PREFIX | $(utc)"
  echo "Cuenta: $(aws sts get-caller-identity --query Account --output text | mask_account) | Región principal: us-east-1"
  echo

  echo "== 1. Inventario EC2 no terminadas (pending, running, stopping, stopped, shutting-down)"
  own=0; foreign=0
  for r in "${REGIONS[@]}"; do
    inv=$(aws ec2 describe-instances --region "$r" \
      --filters "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" \
      --query 'Reservations[].Instances[].{id:InstanceId,estado:State.Name,tipo:InstanceType,
               asg:Tags[?Key==`aws:autoscaling:groupName`]|[0].Value,nombre:Tags[?Key==`Name`]|[0].Value}' \
      --output json 2>/dev/null || echo '[]')
    n_own=$(jq --argjson gs "$OWN_GROUPS" --arg n "$PREFIX-ec2" '[.[] | select((.asg as $a | $gs | index($a)) or .nombre == $n)] | length' <<<"$inv")
    n_all=$(jq 'length' <<<"$inv")
    own=$((own + n_own)); foreign=$((foreign + n_all - n_own))
    echo "  $r: $n_all no terminadas (propias $n_own, ajenas $((n_all - n_own)))"
    jq -r '.[] | "    \(.id) \(.estado) \(.tipo) asg=\(.asg // "-") nombre=\(.nombre // "-")"' <<<"$inv"
  done
  inventory=$((own + foreign))
  echo

  echo "== 2. Oferta de m7i-flex.large en us-east-1a/us-east-1b (no garantiza cuota ni capacidad)"
  offer=$(aws ec2 describe-instance-type-offerings --region us-east-1 --location-type availability-zone \
    --filters Name=instance-type,Values=m7i-flex.large Name=location,Values=us-east-1a,us-east-1b \
    --query 'InstanceTypeOfferings[].Location' --output text 2>/dev/null | tr '\t' ' ')
  if [[ "$offer" == *us-east-1a* && "$offer" == *us-east-1b* ]]; then ok "ofrecida en: $offer"; else fail "m7i-flex.large no ofrecida en ambas zonas ($offer)"; fi
  echo

  echo "== 3. Otros ASG con capacidad deseada > 0 (ambas regiones)"
  others=""
  for r in "${REGIONS[@]}"; do
    o=$(aws autoscaling describe-auto-scaling-groups --region "$r" \
      --query "AutoScalingGroups[?DesiredCapacity > \`0\` && AutoScalingGroupName != '$ASG'].[AutoScalingGroupName,DesiredCapacity]" \
      --output text 2>/dev/null)
    [ -n "$o" ] && others+="$r: $o; "
  done
  if [ -z "$others" ]; then ok "ninguno"; else fail "existen otros ASG activos: $others"; fi
  echo

  echo "== 4. Estado del grupo $ASG"
  g=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --query 'AutoScalingGroups[0]' --output json 2>/dev/null || echo null)
  if [ "$g" = "null" ] || [ -z "$g" ]; then
    fail "no existe el ASG $ASG"; max=0; desired=0; members=0
  else
    max=$(jq '.MaxSize' <<<"$g"); desired=$(jq '.DesiredCapacity' <<<"$g"); members=$(jq '.Instances | length' <<<"$g")
    echo "  mín $(jq '.MinSize' <<<"$g") · deseada $desired · máx $max · miembros $members · salud $(jq -r '.HealthCheckType' <<<"$g")"
    jq -r '.Instances[] | "    \(.InstanceId) \(.AvailabilityZone) \(.LifecycleState) \(.HealthStatus)"' <<<"$g"
    if [ "$members" -eq "$desired" ]; then ok "miembros = deseada ($members)"; else fail "miembros ($members) ≠ deseada ($desired): esperar estabilidad"; fi
    inservice=$(jq '[.Instances[] | select(.LifecycleState=="InService" and .HealthStatus=="Healthy")] | length' <<<"$g")
    if [ "$inservice" -eq "$desired" ]; then ok "InService/Healthy = deseada"; else fail "solo $inservice de $desired InService/Healthy"; fi
    if [ "$members" -ge 2 ]; then ok "al menos 2 miembros (requisito de la falla en 0.1.2)"; else fail "menos de 2 miembros"; fi
  fi
  echo

  echo "== 5. Destinos del Target Group"
  TG=$(tg_arn "$PREFIX")
  if [ "$TG" = "None" ]; then fail "no existe $PREFIX-tg"; else
    th=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json)
    jq -r '.TargetHealthDescriptions[] | "    \(.Target.Id) \(.TargetHealth.State) \(.TargetHealth.Reason // "")"' <<<"$th"
    nh=$(jq '[.TargetHealthDescriptions[] | select(.TargetHealth.State=="healthy")] | length' <<<"$th")
    nt=$(jq '.TargetHealthDescriptions | length' <<<"$th")
    if [ "$nt" -eq "$desired" ] && [ "$nh" -eq "$desired" ]; then ok "$nh de $nt destinos healthy"; else fail "destinos healthy $nh / registrados $nt / deseada $desired"; fi
  fi
  echo

  echo "== 6. Cálculo de capacidad (límite docente $LIMIT, sumando regiones)"
  a=$((foreign + max + RESERVE)); b=$((inventory + RESERVE))
  echo "  EC2 ajenas $foreign + máx $max + reserva $RESERVE = $a"
  if [ "$a" -le "$LIMIT" ]; then ok "ajenas + máx + reserva ≤ $LIMIT"; else fail "ajenas + máx + reserva = $a > $LIMIT"; fi
  echo "  inventario $inventory + reserva $RESERVE = $b"
  if [ "$b" -le "$LIMIT" ]; then ok "inventario + reserva ≤ $LIMIT"; else fail "inventario + reserva = $b > $LIMIT"; fi
  echo

  echo "== 7. Alarmas de la política y alarmas informativas"
  al=$(aws cloudwatch describe-alarms --alarm-name-prefix "$(policy_alarm_prefix "$PREFIX" "$ASG")" \
    --query 'MetricAlarms[].[AlarmName,StateValue]' --output text 2>/dev/null)
  if [ -n "$al" ]; then while IFS= read -r l; do echo "    $l"; done <<<"$al"; else echo "    (sin alarmas de la política)"; fi
  if [ "$(grep -c -E 'AlarmHigh|AlarmLow' <<<"$al")" -ge 2 ]; then ok "AlarmHigh y AlarmLow presentes"; else fail "faltan AlarmHigh/AlarmLow de la política"; fi
  # shellcheck disable=SC2046
  aws cloudwatch describe-alarms --alarm-names $(informative_alarms "$PREFIX") \
    --query 'MetricAlarms[].[AlarmName,StateValue,ActionsEnabled]' --output text 2>/dev/null | sed 's/^/    /'
  echo

  echo "== 8. Sesión"
  echo "  minutos restantes declarados: $SESSION_MIN"
  if [ "$SESSION_MIN" -ge 60 ]; then ok "≥ 60 min para prueba, observación, contingencia y cierre"; else fail "sesión < 60 min: no iniciar el ensayo"; fi
  echo

  if [ "${#nogo[@]}" -eq 0 ]; then
    echo "RESULTADO: GO ($(utc))"
  else
    echo "RESULTADO: NO-GO ($(utc)) — ${#nogo[@]} condición(es):"
    printf '  - %s\n' "${nogo[@]}"
  fi
} 2>&1 | mask_account | tee "$OUT"

echo "Registro: $OUT"
grep -q '^RESULTADO: GO' "$OUT"
