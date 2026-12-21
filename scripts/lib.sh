#!/usr/bin/env bash
# Funciones comunes U3 / Examen Transversal. Los recursos se resuelven por NOMBRE directamente en AWS, de modo que
# las consultas son independientes de Terraform (verificación independiente).
# Requiere: aws cli v2, jq, curl, date (GNU).

# Regiones que cuentan para el límite docente de 6 EC2 por cuenta.
# shellcheck disable=SC2034  # se usa en los scripts que cargan lib.sh
REGIONS=(us-east-1 us-west-2)

utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
utc_ms() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ; }
stamp() { date -u +%Y%m%dT%H%M%SZ; }

# Enmascara el ID de cuenta (12 dígitos) dejando los 4 últimos.
mask_account() { sed -E 's/([^0-9]|^)[0-9]{8}([0-9]{4})([^0-9]|$)/\1********\2\3/g'; }

require_tools() {
  local t
  for t in "$@"; do
    command -v "$t" >/dev/null 2>&1 || { echo "ERROR: falta la herramienta '$t'" >&2; exit 2; }
  done
}

# Nombre del ASG (Examen Transversal): deja de ser fijo. El reemplazo de ASG crea
# <prefijo>-asg-<release> (p. ej. -asg-et) y retira <prefijo>-asg; durante la transición coexisten.
# asg_names <prefijo>: lista los grupos <prefijo>-asg y <prefijo>-asg-* de us-east-1, del más antiguo
# al más reciente (CreatedTime). Sin salida si no existe ninguno.
asg_names() {
  aws autoscaling describe-auto-scaling-groups --region us-east-1 \
    --query "AutoScalingGroups[?AutoScalingGroupName=='$1-asg' || starts_with(AutoScalingGroupName, '$1-asg-')].[CreatedTime,AutoScalingGroupName]" \
    --output text 2>/dev/null | sort | awk 'NF == 2 {print $2}'
}

# asg_name <prefijo>: ASG_NAME si está definido; si no, el único grupo existente; si hay dos o más,
# el más reciente por CreatedTime (aviso por stderr). Si no existe ninguno, <prefijo>-asg (nombre base,
# para mensajes de «no existe» y verificaciones de limpieza).
asg_name() {
  if [ -n "${ASG_NAME:-}" ]; then printf '%s' "$ASG_NAME"; return; fi
  local names n
  names=$(asg_names "$1")
  n=$(grep -c . <<<"$names")
  if [ "$n" -eq 0 ]; then
    printf '%s-asg' "$1"
  elif [ "$n" -eq 1 ]; then
    printf '%s' "$names"
  else
    echo "AVISO: coexisten $n grupos ($(tr '\n' ' ' <<<"$names")); se usa el más reciente. Fijar ASG_NAME para elegir otro." >&2
    tail -n 1 <<<"$names"
  fi
}

# Prefijo de las alarmas que AWS crea para la política target tracking del grupo indicado.
# Termina en «-Alarm» para que el grupo base (…-asg) no coincida con las alarmas de …-asg-et.
# Uso: policy_alarm_prefix <prefijo> [nombre_asg]
policy_alarm_prefix() { printf 'TargetTracking-%s-Alarm' "${2:-$(asg_name "$1")}"; }

# Alarmas informativas creadas por Terraform (sin acciones).
informative_alarms() { printf '%s-unhealthy-hosts %s-target-5xx' "$1" "$1"; }

tg_arn() {
  aws elbv2 describe-target-groups --names "$1-tg" \
    --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null || echo "None"
}

alb_arn() {
  aws elbv2 describe-load-balancers --names "$1-alb" \
    --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null || echo "None"
}

alb_dns() {
  aws elbv2 describe-load-balancers --names "$1-alb" \
    --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null || echo "None"
}

# Dimensiones de AWS/ApplicationELB a partir de los ARN:
#   TargetGroup  = targetgroup/<nombre>/<id>
#   LoadBalancer = app/<nombre>/<id>
arn_suffix_tg() { sed -E 's#^.*:(targetgroup/.*)$#\1#' <<<"$1"; }
arn_suffix_lb() { sed -E 's#^.*:loadbalancer/(.*)$#\1#' <<<"$1"; }

# Bucket de coordinación (plan A: <prefijo>-coord-<sufijo>; plan B: COORD_BUCKET).
coord_bucket() {
  if [ -n "${COORD_BUCKET:-}" ]; then printf '%s' "$COORD_BUCKET"; return; fi
  aws s3api list-buckets --query "Buckets[?starts_with(Name, '$1-coord')].Name | [0]" --output text 2>/dev/null || echo "None"
}

to_epoch() { date -u -d "$1" +%s 2>/dev/null || echo 0; }

# Directorio de evidencias del repositorio.
evid_dir() {
  local d
  d="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/evidencias"
  mkdir -p "$d"
  printf '%s' "$d"
}
