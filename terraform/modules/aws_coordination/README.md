# Módulo `aws_coordination` (plan A)

> **Estado: no se usa.** El apply de la etapa 1 (run 49014604628, 2026-12-12) falló con `AccessDenied` en
> `s3:GetBucketObjectLockConfiguration` (SCP del Learner Lab). Se aplicó el plan B: el root ya no llama a este módulo,
> los bloques `removed` (`destroy = false`) retiraron el bucket del state sin borrarlo y el pipeline lo administra con
> `scripts/coord_bucket.sh`. El código se conserva como registro del intento.

Bucket S3 privado que el Portal U3 usa para coordinar los ensayos entre todas las instancias del grupo
y conservar sus registros. Es distinto del bucket del state de Terraform.

| Elemento | Valor |
|---|---|
| Nombre | `<name_prefix>-coord-<sufijo>` (sufijo aleatorio de 6 hex con `random_id`) |
| Prefijo de control | `<name_prefix>/control` (igual en todos los backends) |
| Acceso | Bloqueo de acceso público completo; ownership `BucketOwnerEnforced` (sin ACL) |
| Cifrado | SSE-S3 (`AES256`) por defecto |
| Versionado | Habilitado |
| `force_destroy` | `true`: el cierre exporta antes `control/events/` (sin `operator.json`) y luego destruye por pipeline |

Salidas: `bucket`, `arn`, `prefix`.

`operator.json` (token del operador) **no** lo crea Terraform: se carga fuera del pipeline, después de la
etapa 1, y nunca entra en Git, Terraform, ZIP ni evidencias.

## Riesgo conocido: `s3:GetBucketObjectLockConfiguration`

El ejemplo docente (Red Aula U3) observó que la organización del Learner Lab deniega
`s3:GetBucketObjectLockConfiguration`, lectura que el provider AWS realiza para administrar `aws_s3_bucket`.
Se intenta igual con este módulo. Si el apply de la etapa 1 falla con `AccessDenied` en esa operación:

1. No reintentar: capturar el error (C12b) y registrarlo en la bitácora.
2. Aplicar la **Fase A2** (plan B): bloques `removed` con `destroy = false` para que Terraform olvide el bucket
   sin borrarlo, y `scripts/coord_bucket.sh ensure|destroy` ejecutado por el pipeline con AWS CLI.
