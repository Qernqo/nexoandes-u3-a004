#!/usr/bin/env bash
# Funciones comunes U3. Los recursos se resuelven por NOMBRE directamente en AWS, de modo que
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

# ASG con nombre ESTABLE (U3): <prefijo>-asg (es entrada del user data del Portal).
asg_name() { printf '%s-asg' "$1"; }

# Prefijo de las alarmas que AWS crea para la política target tracking.
policy_alarm_prefix() { printf 'TargetTracking-%s' "$(asg_name "$1")"; }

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
