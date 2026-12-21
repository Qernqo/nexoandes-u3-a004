#!/usr/bin/env bash
# Seguimiento del REEMPLAZO DE ASG (Examen Transversal) por API, independiente de Terraform.
# Que el apply termine no basta: el reemplazo concluye cuando el grupo base ya no existe y todos los
# destinos del Target Group son del grupo nuevo y están healthy.
#
# Marcas (hora UTC de la primera muestra que lo observa; la hora del evento AWS se toma de las actividades):
#   u1 grupo nuevo creado (además, CreatedTime del grupo)
#   u2 primer destino del grupo nuevo healthy
#   u3 dos destinos del grupo nuevo healthy
#   u4 primer destino del grupo base en draining (o retirado del Target Group)
#   u5 grupo base ausente y destinos solo del grupo nuevo, todos healthy
#
# Uso: follow_replacement.sh <prefijo> <asg_base> <asg_nuevo> [intervalo_s=15] [timeout_s=1800]
#   ej.: follow_replacement.sh na-u3-c50-a004 na-u3-c50-a004-asg na-u3-c50-a004-asg-et
# Salida: evidencias/<fecha>_reemplazo.csv y evidencias/<fecha>_reemplazo_resumen.txt.
# Código de salida: 0 si alcanza u5; 1 si vence el plazo; 2 por argumentos.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
BASE=${2:?asg_base requerido}
NEW=${3:?asg_nuevo requerido}
INTERVAL=${4:-15}
TIMEOUT=${5:-1800}
[ "$BASE" != "$NEW" ] || { echo "ERROR: asg_base y asg_nuevo deben ser distintos"; exit 2; }

TG=$(tg_arn "$PREFIX")
[ "$TG" != "None" ] || { echo "ERROR: no existe $PREFIX-tg"; exit 1; }

STAMP=$(stamp)
OUT="$(evid_dir)/${STAMP}_reemplazo.csv"
SUMMARY="$(evid_dir)/${STAMP}_reemplazo_resumen.txt"
echo "utc,base_existe,base_deseada,base_inservice,base_ids,nuevo_existe,nuevo_deseada,nuevo_inservice,nuevo_ids,tg_total,tg_healthy,tg_healthy_nuevo,tg_healthy_base,tg_draining_base,tg_fuera,tg_detalle,marcas" > "$OUT"

u1=""; u2=""; u3=""; u4=""; u5=""; new_created=""
min_healthy=""; samples=0
base_seen_ids=""
deadline=$(( $(date +%s) + TIMEOUT ))
running=1
trap 'running=0' INT TERM

echo "[$(utc)] Seguimiento del reemplazo | base $BASE -> nuevo $NEW | TG $PREFIX-tg | cada ${INTERVAL}s, plazo ${TIMEOUT}s"
echo "Registro: $OUT"

group_json() {
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$1" \
    --query 'AutoScalingGroups[0]' --output json 2>/dev/null || echo 'null'
}

while [ "$running" -eq 1 ]; do
  t0=$(date +%s)
  now=$(utc)
  b=$(group_json "$BASE"); n=$(group_json "$NEW")
  th=$(aws elbv2 describe-target-health --target-group-arn "$TG" --output json 2>/dev/null) || th=""
  [ "$running" -eq 1 ] || break
  if [ -z "$th" ]; then
    echo "[$now] consulta de destinos fallida: muestra no registrada (no equivale a 0 destinos)"
  else
    row=$(jq -n --argjson b "${b:-null}" --argjson n "${n:-null}" --argjson th "$th" --arg seen "$base_seen_ids" '
      def ids(g): [g.Instances[]?.InstanceId];
      (ids($b)) as $bi | (ids($n)) as $ni | ($bi + ($seen | split(" ") | map(select(. != "")))) as $ball
      | $th.TargetHealthDescriptions as $t
      | {
          base_existe: ($b != null), base_deseada: ($b.DesiredCapacity // ""),
          base_inservice: ([$b.Instances[]? | select(.LifecycleState == "InService")] | length),
          base_ids: ($bi | join(" ")),
          nuevo_existe: ($n != null), nuevo_deseada: ($n.DesiredCapacity // ""),
          nuevo_inservice: ([$n.Instances[]? | select(.LifecycleState == "InService")] | length),
          nuevo_ids: ($ni | join(" ")), nuevo_creado: ($n.CreatedTime // ""),
          tg_total: ($t | length),
          tg_healthy: ([$t[] | select(.TargetHealth.State == "healthy")] | length),
          tg_healthy_nuevo: ([$t[] | select(.TargetHealth.State == "healthy" and (.Target.Id as $i | $ni | index($i)))] | length),
          tg_healthy_base: ([$t[] | select(.TargetHealth.State == "healthy" and (.Target.Id as $i | $ball | index($i)))] | length),
          tg_draining_base: ([$t[] | select(.TargetHealth.State == "draining" and (.Target.Id as $i | $ball | index($i)))] | length),
          tg_base_registrados: ([$t[] | select(.Target.Id as $i | $ball | index($i))] | length),
          tg_fuera: ([$t[] | select(.Target.Id as $i | ($ni | index($i)) == null)] | length),
          tg_detalle: ([$t[] | .Target.Id as $i
                        | "\($i):\(.TargetHealth.State):\(if ($ni | index($i)) then "nuevo" elif ($ball | index($i)) then "base" else "otro" end)"]
                       | join(" "))
        }')
    get() { jq -r --arg k "$1" '.[$k] | tostring' <<<"$row"; }
    bex=$(get base_existe); nex=$(get nuevo_existe)
    th_ok=$(get tg_healthy); hn=$(get tg_healthy_nuevo); dr=$(get tg_draining_base)
    breg=$(get tg_base_registrados); fuera=$(get tg_fuera); ttot=$(get tg_total)
    [ -n "$(get base_ids)" ] && base_seen_ids=$(tr ' ' '\n' <<<"$base_seen_ids $(get base_ids)" | sort -u | tr '\n' ' ')
    marks=""
    if [ -z "$u1" ] && [ "$nex" = "true" ]; then u1=$now; new_created=$(get nuevo_creado); marks+="u1 "; fi
    if [ -z "$u2" ] && [ "$hn" -ge 1 ]; then u2=$now; marks+="u2 "; fi
    if [ -z "$u3" ] && [ "$hn" -ge 2 ]; then u3=$now; marks+="u3 "; fi
    if [ -z "$u4" ] && [ -n "$u3" ] && { [ "$dr" -ge 1 ] || { [ -n "$base_seen_ids" ] && [ "$breg" -lt "$(wc -w <<<"$base_seen_ids")" ]; }; }; then
      u4=$now; marks+="u4 "
    fi
    if [ -z "$u5" ] && [ "$bex" = "false" ] && [ "$nex" = "true" ] && [ "$fuera" -eq 0 ] \
       && [ "$ttot" -ge 1 ] && [ "$th_ok" -eq "$ttot" ]; then
      u5=$now; marks+="u5 "
    fi
    samples=$((samples + 1))
    if [ -z "$min_healthy" ] || [ "$th_ok" -lt "$min_healthy" ]; then min_healthy=$th_ok; fi

    jq -r --arg now "$now" --arg m "${marks% }" '[ $now, .base_existe, .base_deseada, .base_inservice, .base_ids,
        .nuevo_existe, .nuevo_deseada, .nuevo_inservice, .nuevo_ids, .tg_total, .tg_healthy, .tg_healthy_nuevo,
        .tg_healthy_base, .tg_draining_base, .tg_fuera, .tg_detalle, $m ] | map(tostring) | @csv' <<<"$row" >> "$OUT"
    echo "[$now] base=$bex nuevo=$nex | destinos healthy $th_ok/$ttot (nuevo $hn, base drenando $dr, fuera del nuevo $fuera) ${marks:+<- $marks}"
  fi

  [ -n "$u5" ] && break
  if [ "$(date +%s)" -ge "$deadline" ]; then echo "[$(utc)] Plazo vencido sin u5"; break; fi
  while [ "$running" -eq 1 ] && [ $(( $(date +%s) - t0 )) -lt "$INTERVAL" ]; do sleep 1; done
done

{
  echo "Reemplazo de ASG | prefijo $PREFIX | base $BASE -> nuevo $NEW | generado $(utc)"
  echo "Fuente: AWS API (describe-auto-scaling-groups, describe-target-health) cada ${INTERVAL}s; registro $(basename "$OUT")"
  echo
  echo "Marcas (hora de la muestra que lo observó, UTC):"
  echo "  u1 grupo nuevo creado ........................ ${u1:-no observado} (CreatedTime: ${new_created:-—})"
  echo "  u2 primer destino nuevo healthy .............. ${u2:-no observado}"
  echo "  u3 dos destinos nuevos healthy ............... ${u3:-no observado}"
  echo "  u4 primer destino base en draining/retirado .. ${u4:-no observado}"
  echo "  u5 base ausente y destinos solo nuevos ....... ${u5:-no observado}"
  echo "  muestras: $samples · mínimo de destinos healthy observado: ${min_healthy:-—}"
  echo
  echo "RESULTADO: $([ -n "$u5" ] && echo "reemplazo concluido (u5)" || echo "reemplazo NO concluido en el plazo")"
  for g in "$BASE" "$NEW"; do
    echo
    echo "== Actividades de $g (incluye grupos eliminados)"
    aws autoscaling describe-scaling-activities --auto-scaling-group-name "$g" --include-deleted-groups \
      --max-items 20 --query 'Activities[].[StartTime,EndTime,StatusCode,Description,Cause]' --output text 2>&1 \
      | sed 's/^/  /' || true
  done
} 2>&1 | mask_account | tee "$SUMMARY"

[ -n "$u5" ]
