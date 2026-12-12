#!/usr/bin/env bash
# Plan B del bucket de coordinación del Portal U3 (gestionado por el pipeline con AWS CLI).
# Motivo: la SCP del Learner Lab deniega s3:GetBucketObjectLockConfiguration, lectura que el
# provider de Terraform necesita para administrar aws_s3_bucket (apply de la etapa 1 fallido).
#
# Uso:
#   coord_bucket.sh ensure  <bucket>                         # idempotente: crea si falta y aplica la configuración
#   coord_bucket.sh destroy <bucket> [prefijo] [dir_export]  # exporta control/events/ y borra versiones y bucket
#
# No lee ni escribe operator.json: ensure no toca objetos y destroy excluye ese archivo de la exportación.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

OP=${1:?operación requerida: ensure | destroy}
BUCKET=${2:?nombre del bucket requerido}
REGION=us-east-1
[[ "$BUCKET" =~ ^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$ ]] || { echo "Nombre de bucket no válido: $BUCKET"; exit 2; }
# Identidad desde el nombre: na-u3-<curso>-<alumno>-coord-<sufijo>
COURSE=$(awk -F- '{print $3}' <<<"$BUCKET"); STUDENT=$(awk -F- '{print $4}' <<<"$BUCKET")

exists() { aws s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; }

ensure() {
  if exists; then
    echo "[$(utc)] El bucket $BUCKET existe: se reutiliza."
  else
    echo "[$(utc)] Creando $BUCKET en $REGION"
    aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" >/dev/null
    aws s3api wait bucket-exists --bucket "$BUCKET"
  fi
  aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-ownership-controls --bucket "$BUCKET" \
    --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
  aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
  aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration \
    '{"Rules":[{"ID":"expirar-versiones-antiguas","Status":"Enabled","Filter":{},
      "NoncurrentVersionExpiration":{"NoncurrentDays":30},
      "AbortIncompleteMultipartUpload":{"DaysAfterInitiation":7}}]}' >/dev/null
  aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging "TagSet=[{Key=proyecto,Value=NexoAndes},{Key=fase,Value=U3},\
{Key=alumno,Value=$STUDENT},{Key=curso,Value=$COURSE},{Key=proveedor,Value=aws},{Key=gestionado_por,Value=pipeline},\
{Key=uso,Value=coordinacion-portal}]"

  # Verificación
  aws s3api head-bucket --bucket "$BUCKET" >/dev/null
  echo "[$(utc)] Verificación de $BUCKET:"
  echo "  versionado:        $(aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text)"
  echo "  cifrado:           $(aws s3api get-bucket-encryption --bucket "$BUCKET" \
    --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text)"
  echo "  bloqueo público:   $(aws s3api get-public-access-block --bucket "$BUCKET" \
    --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' --output text | tr '\t' ' ')"
  echo "  ownership:         $(aws s3api get-bucket-ownership-controls --bucket "$BUCKET" \
    --query 'OwnershipControls.Rules[0].ObjectOwnership' --output text)"
  echo "[$(utc)] OK: bucket de coordinación listo (plan B)."
}

destroy() {
  local prefix=${3:-na-u3-$COURSE-$STUDENT} dir=${4:-$(evid_dir)/eventos_portal}
  if ! exists; then
    echo "[$(utc)] $BUCKET no existe: nada que retirar."
    return 0
  fi
  mkdir -p "$dir"
  echo "[$(utc)] Exportando $prefix/control/events/ (sin operator.json) a $dir"
  aws s3 sync "s3://$BUCKET/$prefix/control/events/" "$dir/" --exclude "*operator.json" --only-show-errors
  echo "  archivos exportados: $(find "$dir" -type f | wc -l)"

  echo "[$(utc)] Borrando todas las versiones y marcadores de $BUCKET"
  local batch n total=0
  while :; do
    batch=$(aws s3api list-object-versions --bucket "$BUCKET" --max-items 1000 --output json \
      | jq '{Objects: ([.Versions[]?, .DeleteMarkers[]?] | map({Key, VersionId})), Quiet: true}')
    n=$(jq '.Objects | length' <<<"$batch")
    [ "$n" -gt 0 ] || break
    aws s3api delete-objects --bucket "$BUCKET" --delete "$batch" >/dev/null
    total=$((total + n))
  done
  echo "  versiones/marcadores borrados: $total"
  aws s3api delete-bucket --bucket "$BUCKET"
  aws s3api wait bucket-not-exists --bucket "$BUCKET"
  if exists; then echo "ERROR: $BUCKET sigue presente"; exit 1; fi
  echo "[$(utc)] OK: $BUCKET eliminado (head-bucket ya no lo encuentra)."
}

case "$OP" in
  ensure) ensure ;;
  destroy) destroy "$@" ;;
  *) echo "Operación desconocida: $OP (use ensure | destroy)"; exit 2 ;;
esac
