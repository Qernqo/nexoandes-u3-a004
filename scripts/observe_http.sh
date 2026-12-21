#!/usr/bin/env bash
# Observador HTTP independiente del endpoint (DNS del ALB) para la actualización y los ensayos:
#   - peticiones PROGRAMADAS cada <intervalo> s a /api/check (no "tras terminar la anterior"),
#   - timeout <timeout> s, SIN reintentos y SIN cookies (mide el reparto real del ALB),
#   - cada petición en segundo plano: un timeout no retrasa la siguiente.
# Debe ejecutarse desde una IP autorizada en operator_cidrs (tu PC o CloudShell).
# No registra accountId (la respuesta de /api/check lo incluye en identity).
#
# Uso: observe_http.sh <endpoint> <etiqueta> [intervalo_s=2] [timeout_s=5]
#   ej.: observe_http.sh "http://na-u3-c50-a004-alb-123.us-east-1.elb.amazonaws.com" demanda
# Detener: Ctrl+C (o crear el archivo STOP indicado).
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools curl jq date

ENDPOINT=${1:?endpoint requerido}; ENDPOINT=${ENDPOINT%/}
LABEL=${2:?etiqueta requerida (ej. demanda)}
INTERVAL=${3:-2}
TIMEOUT=${4:-5}

OUTDIR=$(evid_dir)
STAMP=$(stamp)
OUT="$OUTDIR/${STAMP}_${LABEL}_http.csv"
META="$OUTDIR/${STAMP}_${LABEL}_http.meta"
STOP="$OUTDIR/${STAMP}_${LABEL}.STOP"

# phase (U3 | ET) y package_version (0.1.2 | 1.0.0) identifican el paquete; app_version y build, la versión funcional.
echo "seq,programada_utc,enviada_utc,http_code,curl_exit,tiempo_s,functional,app_version,build,phase,package_version,student,course,x,instance_id,private_ip,az,response_utc,error" > "$OUT"
{
  echo "endpoint=$ENDPOINT/api/check"
  echo "inicio_utc=$(utc)"
  echo "intervalo_programado_s=$INTERVAL"
  echo "timeout_s=$TIMEOUT"
  echo "reintentos=0"
  echo "cookies=no"
  echo "cliente=$(uname -sr)"
  echo "curl=$(curl --version | head -n1)"
} > "$META"

EMPTY_FIELDS='"","","","","","","","","","","",""'

probe() {
  local seq=$1 sched=$2 sent body err meta rc code t fields msg disp
  body=$(mktemp); err=$(mktemp)
  sent=$(utc_ms)
  meta=$(curl -sS --max-time "$TIMEOUT" --retry 0 -H 'Cache-Control: no-cache' \
    -o "$body" -w '%{http_code};%{time_total}' "$ENDPOINT/api/check" 2>"$err")
  rc=$?
  code=${meta%%;*}; t=${meta##*;}
  [ -n "$code" ] || code="000"
  if jq -e 'type == "object"' "$body" >/dev/null 2>&1; then
    disp=$(jq -r '"\(.identity.instanceId // "-") \(.identity.availabilityZone // "-") functional=\(.functional) \(.app_version // "-") \(.build // "-") \(.phase // "-")/\(.package_version // "-")"' "$body")
    fields=$(jq -r '[.functional, .app_version, .build, .phase, .package_version, .student, .course, .x,
                     .identity.instanceId, .identity.privateIp, .identity.availabilityZone, .response_utc]
                    | map(if . == null then "" else tostring end) | @csv' "$body")
  else
    fields=$EMPTY_FIELDS
    disp="sin JSON"
  fi
  msg=$(head -c 160 "$err" | tr '\n\r",' '    ')
  printf '%s\n' "$seq,$sched,$sent,$code,$rc,$t,$fields,\"$msg\"" >> "$OUT"
  printf '%s  #%-4s HTTP %s  %s\n' "$sent" "$seq" "$code" "$disp"
  rm -f "$body" "$err"
}

running=1
trap 'running=0' INT TERM

echo "Registrando en: $OUT"
echo "Para detener: Ctrl+C  (o: touch $STOP)"
start_ns=$(date +%s%N)
interval_ns=$(( INTERVAL * 1000000000 ))
seq=0
while [ "$running" -eq 1 ] && [ ! -f "$STOP" ]; do
  target=$(( start_ns + seq * interval_ns ))
  now=$(date +%s%N)
  if [ "$target" -gt "$now" ]; then
    d=$(( target - now ))
    sleep "$(printf '%d.%09d' $(( d / 1000000000 )) $(( d % 1000000000 )))" || true
    [ "$running" -eq 1 ] || break
  fi
  sched=$(date -u -d "@$(( target / 1000000000 )).$(printf '%09d' $(( target % 1000000000 )))" +%Y-%m-%dT%H:%M:%S.%3NZ)
  probe "$seq" "$sched" &
  seq=$(( seq + 1 ))
done

wait
echo "fin_utc=$(utc)" >> "$META"
echo "programadas=$seq" >> "$META"
rm -f "$STOP"
echo "Observación terminada. Peticiones programadas: $seq | Archivo: $OUT"
