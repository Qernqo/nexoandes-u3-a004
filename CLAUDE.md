# CLAUDE.md — NexoAndes · Examen Transversal Final (IC106TICL)

## Contexto
- Examen Transversal Final: **cambio operacional controlado** sobre la solución U3 consolidada.
- Identidad: X = 4 · alumno a004 · curso c50. **Se conservan** el prefijo `na-u3-c50-a004` y los nombres heredados
  (el examen pide no renombrar recursos solo para cambiar de fase).
- Base de partida: tag `entrega-u3` (commit bdff18d), etiquetada también como `et-partida`. La infraestructura U3
  se retiró al cierre de U3 y se **restablece desde ese código** en una ejecución separada del cambio evaluado.
- Cuenta: AWS Academy Learner Lab, **us-east-1** (inventario también en us-west-2). Credenciales temporales como
  secrets. Bucket del state nuevo para el examen, misma clave `nexoandes/u3/aws/terraform.tfstate`.
- Azure: **solo documentación técnica** (`docs/azure_contexto.md`). No hay código Azure, no se crea, no se despliega,
  no se consulta su API. El root `terraform/` es exclusivamente AWS.

## Requerimiento del examen (no alterarlo)
- Versión del Portal **`et`** con `build` = commit desplegado (`build_ref`), usando el paquete docente
  `terraform/templates/user_data_et.sh.tpl` (ET 1.0.0). Se **conserva** `user_data_u3.sh.tpl` (versión de partida
  `u3-0.1.2`) para el retorno.
- ASG: mínimo **2**, máximo **3**. Target tracking `ASGAverageCPUUtilization` con objetivo **40 %**.
- Actualización por **reemplazo de ASG** (estrategia heredada de U2, porque la SCP deniega Instance Refresh): endpoint
  estable (mismo ALB y Target Group) y **al menos 2 destinos healthy** durante toda la actualización.
- Ensayos separados de demanda (2 → 3 → 2) y de falla (A → B), sin cambios de configuración simultáneos.

## Restricciones de la plataforma (no negociables)
- `autoscaling:StartInstanceRefresh` **denegado** por SCP: nunca `instance_refresh`.
- `s3:GetBucketObjectLockConfiguration` **denegado**: el bucket de coordinación lo administra el pipeline
  (`scripts/coord_bucket.sh`, plan B de U3). No volver a `aws_s3_bucket` en Terraform.
- Sin IAM nuevo: `LabInstanceProfile`. Sin NAT: salida por IP pública + IGW.
- Límite del curso: **6 EC2** no terminadas sumando us-east-1 y us-west-2. Regla: `EC2 ajenas + máx. ASG + reserva ≤ 6`
  (0 + 3 + 2 = 5). Durante el reemplazo coexisten los dos grupos: 2 + 2 = 4 previstas (peor caso 5 si el grupo
  saliente escalara; no habrá carga durante el cambio).
- ALB solo desde `operator_cidrs` (/32 del operador y, opcional, CloudShell). Afinidad `lb_cookie` 300 s.
- Instancia `m7i-flex.large` (2 vCPU) en us-east-1a/1b; AMI fijada en tfvars.

## Reglas de trabajo
- No ejecutar `terraform apply`, `destroy`, `import`, `state rm/mv`, `untaint` ni editar state.
  Solo `fmt`, `validate`, `test` e `init -backend=false`.
- Sin secretos: ni access keys, ni session token, ni ID de cuenta literal, ni el token del Portal. `operator.json`
  nunca entra en Git, Terraform, ZIP ni evidencias.
- **No modificar la lógica** de `user_data_u3.sh.tpl` ni de `user_data_et.sh.tpl` (artefactos docentes).
- Rama por fase (`docs/et-…`, `feat/et-…`, `fix/et-…`), Conventional Commits en español, PR con: requerimiento
  atendido, diferencia concreta de configuración, verificación y riesgos. Nunca push directo a `main`.
- Versiones: Terraform `>= 1.11, < 2.0` (pipeline 1.13.x), `hashicorp/aws ~> 6.0`. `.terraform.lock.hcl` versionado.
- No cambiar retrospectivamente criterios ni tiempos declarados en `docs/examen/plan_cambio_et.md`.
- Distinguir siempre: hora del dato (CloudWatch), hora del evento (actividad/Portal) y hora de la consulta.

## Decisiones de diseño del examen
- `portal_package` (`u3` | `et`) selecciona la plantilla; `portal_version` (`u3-0.1.2` | `et`) es la versión
  funcional; `asg_release` (`""` | `et`) da el nombre del ASG: `na-u3-c50-a004-asg` (base) o
  `na-u3-c50-a004-asg-et` (cambio). El nombre es **entrada estable** del user data (sin ciclo con el ASG).
- El ASG tiene `lifecycle { create_before_destroy = true }` y `min_elb_capacity = 2` cuando el Portal está habilitado:
  Terraform crea el grupo `et`, espera 2 destinos healthy en el Target Group y recién entonces retira el grupo base
  (drenaje de 30 s). Un único controlador: el pipeline.
- `desired_capacity` sigue sin declararse (la administra la política). La política se recrea junto al grupo nuevo.
- Generador ET (techos en tfvars): `max_load_seconds = 600`, `max_cpu_percent = 90`, `max_workers = 2`.
- Retorno declarado: `git revert` del PR del cambio → pipeline → plan → aprobación → reemplazo de ASG de vuelta a
  `u3-0.1.2` (`asg_release = ""`). Configuración recuperable: tag `et-partida` y versiones previas de la Launch Template.
- Entregables: `EXAMEN_IAC_APELLIDOS_NOMBRE.zip` y `.pdf`.
