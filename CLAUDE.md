# CLAUDE.md — NexoAndes U3 · Portal Operacional en AWS

## Contexto
- Evaluación Sumativa U3 (IC106TICL): monitoreo, autoescalamiento por política y remediación automática.
- Identidad: X = 4 · alumno a004 · curso c50 · prefijo de recursos `na-u3-c50-a004`.
- Cuenta: AWS Academy Learner Lab, región **us-east-1**. Credenciales temporales (~4 h) como secrets de GitHub.
- Base heredada: repositorio `nexoandes-u2-a004` (tag `entrega-u2`): módulos `aws_network` y `aws_portal`,
  pipeline GitHub Actions con `bash -eo pipefail`, plan guardado, aprobación en environment `produccion`.
  La infraestructura U2 ya fue destruida; U3 se redespliega desde código con prefijo `na-u3`.
- Azure: en U2 no se implementó. Es una **restricción heredada documentada**; U3 no la afecta. No crear código Azure.

## Restricciones de la plataforma (no negociables)
- SCP del Learner Lab: `autoscaling:StartInstanceRefresh` está **denegado**. No usar `instance_refresh`.
- No crear ni modificar IAM. Las instancias usan el perfil existente **`LabInstanceProfile`**.
- Límite del curso: **6 EC2 simultáneas por cuenta sumando us-east-1 y us-west-2**, incluidas ajenas, pending,
  stopped y shutting-down. Regla de diseño: `EC2 ajenas + max_size + replacement_reserve ≤ 6`.
- Sin NAT Gateway: salida del bootstrap por IP pública + Internet Gateway (subredes públicas, SG con egress 80/443).
- El ALB solo acepta HTTP 80 desde `var.operator_cidrs`: lista de 1 o 2 IPv4 `/32` (tu IP y, opcional, la de
  CloudShell como observador alternativo). Nunca `0.0.0.0/0`.
- S3: el ejemplo docente observó que la organización deniega `s3:GetBucketObjectLockConfiguration`, lectura que el
  provider necesita para administrar `aws_s3_bucket`. Se intenta igual (decisión del alumno); si falla, plan B
  (ver «Decisiones»). Nunca reintentar en bucle ni pedir permisos IAM.

## Reglas de trabajo
- No ejecutar `terraform apply`, `destroy`, `import`, `state rm/mv`, `untaint` ni editar state. Solo `fmt`,
  `validate`, `test`, `plan` local de revisión si el usuario lo pide.
- No escribir secretos: nada de access keys, session tokens, ID de cuenta literal, ni el token del Portal.
  `operator.json` jamás entra en Git, Terraform, ZIP ni evidencias (está en `.gitignore`).
- **No modificar la lógica de `terraform/templates/user_data_u3.sh.tpl`** (artefacto docente v0.1.2).
- Cada fase: rama `feat/...`, `fix/...` o `docs/...`, commits pequeños con Conventional Commits en español,
  y PR con descripción (qué cambia, por qué, cómo se verificó, riesgos). Nunca push directo a `main`.
- Documentación y comentarios en español; nombres de variables en inglés snake_case.
- Versiones: Terraform `>= 1.11, < 2.0` (pipeline 1.13.x), provider `hashicorp/aws ~> 6.0`. Mantener
  `.terraform.lock.hcl` versionado con plataformas linux_amd64, windows_amd64, darwin_amd64 y darwin_arm64.
- Tags por defecto: `proyecto=NexoAndes`, `fase=U3`, `alumno=a004`, `curso=c50`, `proveedor=aws`,
  `gestionado_por=terraform`. Propagar a instancias, volúmenes y ENI desde la Launch Template.

## Decisiones de diseño U3 (respetarlas)
- ASG con **nombre estable** `na-u3-c50-a004-asg` (es entrada del user data; evita ciclos).
- `desired_capacity` **no se declara** en Terraform: lo administra la política. Terraform gestiona min/max,
  Launch Template, salud, métricas del grupo y la política. Al subir `min_size` de 0 a 2, AWS ajusta desired al mínimo.
- Capacidad: etapa 1 (preparación) `min=0, max=0`; etapa 2 (operación) `min=2, max=3`; `replacement_reserve=2`
  (3 + 2 = 5 ≤ 6). Validar en variables.
- Salud: Target Group HTTP `/health` (matcher 200, intervalo 10 s, timeout 5 s, umbrales 2/2, drenaje 30 s);
  ASG `health_check_type = "ELB"`, `health_check_grace_period = 300`, `default_instance_warmup = 180`.
- Mantenimiento: `instance_maintenance_policy { min_healthy_percentage = 100, max_healthy_percentage = 150 }`
  (lanzar antes de terminar; cubierto por la reserva de 2).
- Instancia: **`m7i-flex.large`** (2 vCPU, 8 GiB, sin créditos de CPU), validada por el docente en
  **us-east-1a** y **us-east-1b**; subredes fijadas en esas zonas. Costo ≈ USD 0,096/h por instancia.
- Política: **target tracking** `ASGAverageCPUUtilization` objetivo **25 %**. Requiere **monitoreo detallado**
  (1 min) en la Launch Template. Con 2 procesos al 70 % en una instancia de 2 vCPU ≈ 70 % en esa instancia;
  promedio del grupo con 2 instancias ≈ 36 % (> 25 %), con 3 ≈ 25 %.
- Afinidad: Target Group con `stickiness { type = "lb_cookie", cookie_duration = 300, enabled = true }` para que la
  consulta y el POST del navegador lleguen a la misma instancia. El observador (`curl` sin cookies) sigue viendo
  el reparto real. Debe figurar en el plan autorizado por el docente.
- Portal 0.1.2: el bootstrap termina con error si `/health` no responde 200 en 30 s (revisar cloud-init);
  `check_capacity` exige miembros = capacidad deseada y, para la falla, al menos 2 miembros; el cierre de la falla
  exige que la afectada ya no figure en el ASG **ni** en el Target Group (esperar fin del drenaje, 30 s).
- Alarmas informativas **sin acciones**: `UnHealthyHostCount >= 1` (1 min) y `HTTPCode_Target_5XX_Count >= 1` (1 min).
- Panel CloudWatch `na-u3-c50-a004-panel` con demanda, capacidad, salud, errores y alarmas.
- Bucket S3 de coordinación `na-u3-c50-a004-coord-<sufijo>` (privado, cifrado SSE-S3, versionado, bloqueo público),
  prefijo `na-u3-c50-a004/control`. Distinto del bucket del state.
  - Plan A: módulo Terraform `aws_coordination`.
  - Plan B (solo si el apply falla con AccessDenied en GetBucketObjectLockConfiguration): bloque `removed`
    con `destroy = false` para sacarlo del state sin borrarlo, script `scripts/coord_bucket.sh ensure|destroy`
    ejecutado por el pipeline con AWS CLI, y nombre del bucket como variable `coord_bucket_name`. El error y el
    cambio de plan se registran en la bitácora.
- Generador (techos del paquete, a autorizar por el docente): `max_load_seconds=300`, `max_cpu_percent=70`,
  `max_workers=2`.
