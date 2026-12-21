# NexoAndes U3 — Portal Operacional en AWS: monitoreo, autoescalamiento y remediación automática

**Examen Transversal Final:** cambio operacional controlado a la versión `et` (ver la sección siguiente).

Evaluación Sumativa U3 · Automatización de Infraestructura con IaC (IC106TICL).
Identidad: **X = 4 · alumno a004 · curso c50** · prefijo de recursos `na-u3-c50-a004` · región `us-east-1`.

## Examen Transversal: versión `et` (2026-12-21)

> Esta sección resume el **cambio operacional controlado** del Examen Transversal Final sobre la solución U3. El
> resto del README describe la base U3, que se conserva para el retorno.

### Requerimiento y resultado

| Requerimiento | Resultado comprobado | Evidencia |
|---|---|---|
| Portal **`et`** con `build` = commit desplegado | `et` / `92c930e` en el 100 % de las respuestas finales, servidas por IDs del grupo nuevo | `evidencias/analisis_actualizacion_et.md` |
| ASG mín 2 / máx 3, target tracking `ASGAverageCPUUtilization` **40 %** | Política al 40 % (AlarmHigh > 40 %, 3 × 60 s; AlarmLow < 28 %, 15 × 60 s) | `evidencias/20261221T030722Z_E03_et_final_estado.txt` |
| Reemplazo con la estrategia heredada, endpoint estable y ≥ 2 healthy | Reemplazo de ASG `-asg` → `-asg-et` en el mismo ALB/TG; mínimo 2 healthy; 0 errores HTTP | Run `50717842646` · `analisis_actualizacion_et.md` |
| Demanda 2 → 3 → 2 | Aumento a las 03:18:30 (AlarmHigh) y reducción a las 03:39:21 (AlarmLow); ACEPTADO | `evidencias/analisis_demanda_et.md` |
| Falla A → B con función de B por el ALB | A `i-00ab9e8f533f2d821` → B `i-088c69e81d1ffe5c3`; t1 26 s; t5 2 min 37 s; ACEPTADO | `evidencias/analisis_falla_et.md` |
| Azure conservado y separado | Diseño v1 documentado, no implementado (restricción de U2); root AWS sin `azurerm` | [`docs/azure_contexto.md`](docs/azure_contexto.md) |

Análisis previo, plan y criterios (fijados antes del cambio): [`docs/examen/analisis_cambio_et.md`](docs/examen/analisis_cambio_et.md),
[`docs/examen/plan_cambio_et.md`](docs/examen/plan_cambio_et.md). Cronología, errores y decisiones:
[`docs/examen/bitacora_et.md`](docs/examen/bitacora_et.md). Plan posterior: [`docs/examen/coherencia_post.md`](docs/examen/coherencia_post.md).

### Diferencia de configuración

| Entrada (`terraform.tfvars`) | Partida (`et-partida`) | Cambio |
|---|---|---|
| `portal_package` / `portal_version` | `u3` / `u3-0.1.2` | `et` / `et` |
| `asg_release` (nombre del ASG) | `""` → `na-u3-c50-a004-asg` | `et` → `na-u3-c50-a004-asg-et` |
| `cpu_target` | 25 | 40 |
| `max_load_seconds` · `max_cpu_percent` · `max_workers` | 300 · 70 · 2 | 600 · 90 · 2 (techos validados según el paquete) |
| `min_size` · `max_size` · `replacement_reserve` | 2 · 3 · 2 | sin cambios |

En el módulo `aws_portal`, la plantilla se elige con `user_data_${portal_package}.sh.tpl`. El ASG usa
`lifecycle { create_before_destroy = true }` y `min_elb_capacity = 2`, y la política se recrea junto con el grupo.

**Adaptación por una restricción del paquete ET 1.0.0:** su bootstrap no da permisos sobre el venv al usuario del
servicio (`status=203/EXEC`). Para el paquete `et`, el user data es un **envoltorio solo ASCII** que hace dos cosas:
- escribe un drop-in de systemd con `ExecStartPre=+`, con las mismas dos líneas que trae U3 0.1.2;
- ejecuta con `exec` la plantilla docente, guardada en base64/gzip y **sin modificar**.

Antes se probó un multipart MIME y no funcionó, porque cloud-init 26.2 corrompe sus caracteres no ASCII
(PR #14 → PR #15).

### Estrategia de actualización y retorno

- **Reemplazo de ASG** (heredado de U2; la SCP deniega `autoscaling:StartInstanceRefresh`). Al cambiar `asg_release`
  cambia el nombre del grupo. Terraform crea `-asg-et` en el **mismo Target Group**, espera 2 destinos healthy de
  ese grupo y recién entonces destruye el grupo anterior, con un drenaje de 30 s. El pipeline es el único
  controlador: `follow_replacement.sh` sigue el resultado real hasta que el grupo anterior desaparece (u5).
- **Retorno declarado:** `git revert` del cambio → PR → plan → aprobación → reemplazo de ASG hacia `u3-0.1.2`
  (`asg_release = ""`). La configuración recuperable es el tag `et-partida` más las versiones previas de la Launch
  Template. No se ejecutó: la actualización cumplió los criterios en el tercer intento.

### Capacidad y reserva

Límite del curso: 6 EC2 no terminadas, sumando us-east-1 y us-west-2. Conteo: **EC2 ajenas 0 + máximo del ASG 3 +
reserva 2 = 5 ≤ 6**. Durante el reemplazo hubo 2 + 2 = 4. Con los grupos fallidos, el inventario llegó a 6 a las
02:24 y se contuvo suspendiendo `Launch` y `ReplaceUnhealthy` solo en esos grupos (ver la bitácora).

### Scripts del examen

```bash
P=na-u3-c50-a004; ENDPOINT=http://<dns-del-alb>
bash scripts/preflight.sh $P pre_cambio_et                      # GO/NO-GO; cuenta como propias las EC2 de cualquier <P>-asg*
bash scripts/observe_http.sh "$ENDPOINT" actualizacion          # /api/check cada 2 s: versión, build, fase y paquete
bash scripts/observe_aws.sh $P actualizacion                    # grupos, instancias por grupo, destinos y su grupo
bash scripts/follow_replacement.sh $P $P-asg $P-asg-et          # marcas u1–u5 hasta que el grupo base desaparece
python3 scripts/analyze_trial.py --mode update --http <http.csv> --aws <aws.csv> \
  --expected-version et --expected-build <ref> [--window-start UTC --window-end UTC]
python3 scripts/analyze_trial.py --mode demand --target-cpu 40 ...   # y --mode fault --target-cpu 40 ...
bash scripts/make_zip.sh APELLIDOS_NOMBRE                       # EXAMEN_IAC_APELLIDOS_NOMBRE.zip
```

`asg_name` es dinámico: si existe un solo grupo `<prefijo>-asg*`, lo usa; si hay dos, toma el más reciente. Con
`ASG_NAME` se puede fijar uno.

### Restricciones del entorno

Están en la §10, más las propias del examen:
- **SCP:** Instance Refresh denegado.
- **S3:** el bucket de coordinación lo administra el pipeline.
- **Límites:** 6 EC2 por cuenta y sesión del Learner Lab de 4 h, renovada durante la demanda.
- **Paquete ET 1.0.0:** permisos del venv.
- **cloud-init 26.2:** corrompe el MIME con caracteres no ASCII.

**Azure** se revisa solo en código y documentación, sin credenciales, consultas, despliegue ni pruebas.

Diagrama del cambio: ![Arquitectura del cambio et](docs/arquitectura_et_aws.png)
(fuente editable: `docs/arquitectura_et_aws.drawio`).

## 1. Propósito

Desplegar desde código el Portal Operacional NexoAndes U3 (paquete docente 0.1.2) en AWS Academy Learner Lab y
demostrar, con ensayos planificados y registros independientes, que:

- la **demanda** (CPU promedio del grupo) se gestiona con una política *target tracking* que agrega y retira
  capacidad sin intervención manual;
- una **falla** de una instancia (HTTP 503 en `/health`) es detectada por el Target Group y **remediada** por el
  Auto Scaling Group con salud ELB, que la reemplaza;
- el estado final coincide con el código y toda la infraestructura se retira al cierre.

## 2. Contenido del repositorio

| Ruta | Contenido |
|---|---|
| `terraform/` | Root: versiones, provider, variables con validaciones, `main.tf`, salidas, `terraform.tfvars`, `.terraform.lock.hcl` (4 plataformas) |
| `terraform/modules/aws_network` | VPC 10.4.0.0/16, subredes públicas en us-east-1a (10.4.10.0/24) y us-east-1b (10.4.20.0/24), IGW, rutas, SG por defecto cerrado |
| `terraform/modules/aws_portal` | SG-ALB / SG-EC2, ALB + listener HTTP 80, Target Group `/health` con afinidad `lb_cookie`, Launch Template (m7i-flex.large, LabInstanceProfile, monitoreo detallado, IMDSv2, user data `base64gzip`), ASG de nombre estable |
| `terraform/modules/aws_coordination` | Bucket S3 de coordinación en Terraform (plan A, **no se usa**: ver §10) |
| `terraform/modules/aws_monitoring` | Política target tracking (CPU 40 % en `et`; 25 % en U3), alarmas informativas sin acciones y panel CloudWatch |
| `terraform/tests/u3_plan.tftest.hcl`, `et_plan.tftest.hcl` | Pruebas IaC con `mock_provider` (sin AWS): 13 de la configuración U3 de partida y 8 del cambio `et` |
| `terraform/templates/user_data_u3.sh.tpl`, `user_data_et.sh.tpl` | Artefactos docentes U3 0.1.2 y ET 1.0.0 (sin modificar) |
| `.github/workflows/infra-u3.yml` | Pipeline `infra-u3-aws`: controles → plan → aprobación (`produccion`) → apply → espera de estabilidad |
| `.checkov.yaml`, `.yamllint` | Análisis de seguridad con omisiones justificadas; lint de YAML |
| `scripts/` | Bucket de coordinación (`coord_bucket.sh`, plan B), preflight, observadores, exportadores, analizador de ensayos, consultas independientes, limpieza, higiene y ZIP |
| `docs/` | Diagrama (`arquitectura_u3_aws.drawio` / `.png`), plan de ensayos (`plan_ensayos_u3.md`), README docente, plantilla U2 heredada |
| `evidencias/` | Registros de preflight, observación, análisis y estado (cuenta enmascarada, sin token) |

## 3. Arquitectura

![Arquitectura U3 AWS](docs/arquitectura_u3_aws.png)

Fuente editable: `docs/arquitectura_u3_aws.drawio` (diagrams.net).

```mermaid
flowchart LR
  subgraph Gestion["Gestión (API)"]
    GH[GitHub · PR] --> GA[Actions infra-u3-aws<br/>controles→plan→aprobación→apply]
    GA <-- state/lock --> S3S[(S3 state)]
  end
  OP[Operador / observador<br/>IP /32] -->|HTTP 80| ALB[ALB] --> TG[Target Group<br/>GET /health · lb_cookie]
  TG --> A[EC2 us-east-1a] & B[EC2 us-east-1b]
  ASG[ASG na-u3-c50-a004-asg<br/>salud ELB · gracia 300 s] -. lanza/reemplaza .-> A & B
  CW[CloudWatch<br/>CPU 1 min · alarmas · panel] --> POL[Target tracking<br/>CPU 25 %] -. capacidad deseada .-> ASG
  A & B -. métricas .-> CW
  A & B <-. coordinación .-> S3C[(S3 coordinación<br/>control/)]
  A & B -. bootstrap apt/PyPI/APIs .-> IGW[Internet Gateway]
  GA -. API AWS .-> ASG
```

**Tráfico:** el operador (IP /32 autorizada) entra por HTTP 80 al ALB; el Target Group reparte entre las instancias
del ASG y comprueba `GET /health` cada 10 s. **Controladores:** la política target tracking ajusta la capacidad
deseada según la CPU promedio del grupo; el ASG reemplaza las instancias que el Target Group marca unhealthy.
**Verificación:** observadores independientes (HTTP cada 2 s y AWS cada 15 s) desde el PC del operador.
**Apoyos:** bucket S3 de coordinación (bloqueo de ensayo, eventos y token del operador), perfil
`LabInstanceProfile` para las consultas API del Portal, y salida del bootstrap por Internet Gateway (sin NAT).

## 4. Módulos, variables y salidas

### Variables principales (`terraform.tfvars` salvo indicación)

| Variable | Valor | Validación |
|---|---|---|
| `x`, `course` | 4, `c50` | 1–254; `cNN` |
| `ami_id` | Ubuntu 24.04 LTS x86_64 de Canonical, fijada | `ami-…` |
| `instance_type` | `m7i-flex.large` | — |
| `availability_zones` | `us-east-1a`, `us-east-1b` | 2 zonas distintas |
| `portal_enabled` | `false` (etapa 1) → `true` (etapa 2) | — |
| `min_size`, `max_size`, `replacement_reserve` | 2, 3, 2 | `min ≥ 2`, `min ≤ max`, `max + reserva ≤ 6`, reserva 1–3 |
| `cpu_target` | 25 | 10–90 |
| `max_load_seconds`, `max_cpu_percent`, `max_workers` | 300, 70, 2 | 5–300, 10–70, 1–2 |
| `portal_version`, `lb_stickiness` | `u3-0.1.2`, `true` | — |
| `operator_cidrs` | **pipeline** (`OPERATOR_CIDR` y `OBSERVER_CIDR` opcional) | 1–2 IPv4 `/32`, nunca `0.0.0.0/0` |
| `build_ref` | **pipeline** (último commit en `terraform/`) | 4–80 caracteres |

### Salidas

`context`, `network`, `portal_endpoint` (DNS del ALB), `compute` (ASG, Launch Template y versión, Target Group,
tipo, mín/máx efectivos, reserva), `coordination` (bucket y prefijo), `monitoring` (política, alarmas, panel y URL
sin ID de cuenta) y `user_data_b64_bytes` (≈ 16 848 de 21 848 permitidos).

## 5. Matriz de señales

| Señal | Fuente · unidad · dimensión | Agregación · periodo | Condición | Criticidad · impacto | Decisión |
|---|---|---|---|---|---|
| CPU promedio del grupo | AWS/EC2 CPUUtilization · % · AutoScalingGroupName | Average · 60 s (detallado) | > 25 % 3 de 3 min (AlarmHigh) · < 22,5 % 15 de 15 min (AlarmLow) | Media · rendimiento y costo | **Acción:** target tracking ±1 instancia |
| Salud del destino | ELB target health · estado · instancia | cada 10 s, timeout 5 s | 2 fallos seguidos de `/health` | Alta · instancia sin servicio | **Acción:** ASG (salud ELB) reemplaza |
| UnHealthyHostCount | AWS/ApplicationELB · Count · TargetGroup, LoadBalancer | Maximum · 60 s | ≥ 1 durante 1 min | Alta · menos capacidad | Alerta sin acción |
| HTTPCode_Target_5XX_Count | AWS/ApplicationELB · Count · TargetGroup, LoadBalancer | Sum · 60 s | ≥ 1 durante 1 min | Media · errores servidos | Alerta sin acción |
| Comprobación funcional | Observador HTTP · código + `functional` · endpoint | cada 2 s, timeout 5 s | 200, `functional=true`, identidad y versión esperadas | Crítica · aceptación | Criterio de aceptación |
| Capacidad del grupo | AWS/AutoScaling GroupDesired/InService · Count · ASG | Maximum · 60 s | 2 ≤ deseada ≤ 3 | Informativa | Panel y verificación |

Las alarmas informativas describen el mismo síntoma que ya corrige la salud ELB: una segunda acción sobre la misma
condición podría provocar reemplazos duplicados. Una alarma sin acción no acredita reparación.

## 6. Qué administra Terraform y qué administran los controladores

| Atributo | Lo administra | Motivo |
|---|---|---|
| Capacidad deseada del ASG | Política target tracking (AWS) | **No se declara** `desired_capacity`: si Terraform la fijara, el siguiente apply desharía el escalamiento. Al subir `min_size` de 0 a 2, AWS ajusta la deseada al mínimo. |
| Mín., máx., Launch Template, salud, gracia, calentamiento, métricas y mantenimiento | Terraform | Configuración deseada, versionada y revisada por PR |
| Alarmas `TargetTracking-…-AlarmHigh/AlarmLow` | AWS (creadas por la política) | Se observan, no se editan |
| Instancias concretas | ASG | Cambian por escalamiento o reemplazo |
| Bucket de coordinación | Pipeline con AWS CLI (**plan B**, `scripts/coord_bucket.sh`): S3 denegó `GetBucketObjectLockConfiguration` a Terraform | Ver §10 |
| `operator.json` | Operador, fuera del pipeline | Secreto: nunca en Git, Terraform, ZIP ni evidencias |

El plan posterior a los ensayos debe decir **«No changes»**: la capacidad deseada no aparece porque no la gestiona
Terraform.

## 7. Despliegue por etapas

1. **Etapa 1 — preparación** (`portal_enabled = false`): red, ALB, Target Group, bucket de coordinación, Launch
   Template, ASG con mín = máx = 0, política, alarmas y panel. PR → plan → aprobación en `produccion` → apply.
2. **Token del operador**: se genera y carga `operator.json` en `s3://<bucket>/na-u3-c50-a004/control/` fuera del
   pipeline (consola S3 o CLI), y se verifica solo su existencia (`head-object`), nunca su contenido.
3. **Etapa 2 — operación** (`portal_enabled = true`, PR propio): el ASG pasa a mín 2 / máx 3; el job espera por API
   (`scripts/wait_stable.sh`) 2 instancias InService/Healthy y 2 destinos healthy. La comprobación HTTP
   (`/api/check`) se hace desde el observador, porque el ALB solo admite la IP del operador.

```bash
# Validación local (sin AWS)
cd terraform && terraform init -backend=false && terraform fmt -check -recursive && terraform validate && terraform test
```

## 8. Operación de los ensayos

Desde el PC del operador (IP autorizada), en la raíz del repositorio:

```bash
P=na-u3-c50-a004
ENDPOINT="http://$(aws elbv2 describe-load-balancers --names $P-alb --query 'LoadBalancers[0].DNSName' --output text)"
bash scripts/preflight.sh $P demanda                 # GO / NO-GO (inventario ≤ 6, grupo estable, sesión)
bash scripts/observe_http.sh "$ENDPOINT" demanda     # terminal 1: /api/check cada 2 s, timeout 5 s
bash scripts/observe_aws.sh $P demanda               # terminal 2: ASG, destinos, CPU, alarmas cada 15 s
# ... ensayo desde el Portal (Generar carga / Iniciar falla) ...
bash scripts/activities.sh $P <desde_utc>
bash scripts/metrics_export.sh $P <desde_utc> <hasta_utc>
bash scripts/alarm_history.sh $P <desde_utc>
python3 scripts/analyze_trial.py --mode demand --http evidencias/<..>_http.csv --aws evidencias/<..>_aws.csv \
  --activities evidencias/<..>_activities.csv --d0 <UTC> --d5 <UTC> --out evidencias/analisis_demanda.md
bash scripts/wait_removed.sh $P <i-afectada>         # falla: t6 antes de cerrar
bash scripts/capture_state.sh $P E07_estado_final
```

El plan de cada ensayo (valores, aceptación, detención y contingencia) está en
[`docs/plan_ensayos_u3.md`](docs/plan_ensayos_u3.md) y requiere autorización docente previa.

## 9. Limpieza

1. Confirmar que no hay ensayo abierto (`/api/status` → `trial: null`).
2. Actions → *Run workflow* → `destroy`: el job exporta `control/events/` (sin `operator.json`) como artifact,
   aplica el plan de destrucción aprobado y ejecuta `scripts/verify_cleanup.sh` (ambas regiones).
3. Retirar el bucket del state y comprobar `head-bucket` → 404. *End Lab* no es limpieza.

## 10. Restricciones y adaptaciones

- **SCP del Learner Lab:** `autoscaling:StartInstanceRefresh` está denegado; no se usa Instance Refresh. Una versión
  nueva de la plantilla solo llega a instancias lanzadas o reemplazadas después.
- **IAM:** no se crean roles; las instancias usan `LabInstanceProfile`.
- **Límite docente:** 6 EC2 por cuenta sumando us-east-1 y us-west-2 (incluidas detenidas y ajenas):
  `ajenas + máx (3) + reserva (2) ≤ 6`. La reserva cubre el mantenimiento «lanzar antes de terminar» (100/150 %).
- **Red:** sin NAT Gateway (costo); el bootstrap sale por IP pública + IGW. El SG de EC2 solo admite 80 desde el ALB.
- **ALB:** HTTP sin TLS (no hay certificado autorizado). Como el token del operador viaja en un encabezado, el ALB
  solo admite 1–2 IPv4 `/32` (operador y, opcional, CloudShell). Afinidad `lb_cookie` (300 s) para que la consulta y
  el POST del navegador lleguen a la misma instancia; el observador sin cookies mide el reparto real.
- **Instancia:** `m7i-flex.large` (2 vCPU, 8 GiB, sin créditos de CPU), validada por el docente en us-east-1a/1b;
  ≈ USD 0,096/h por instancia. Monitoreo detallado (1 min) para que la política evalúe una carga de 300 s.
- **S3 (plan B aplicado):** el ejemplo docente observó que la organización deniega
  `s3:GetBucketObjectLockConfiguration`, lectura que el provider necesita para administrar `aws_s3_bucket`. Se intentó
  igual con Terraform (plan A): el apply de la etapa 1 (run 49014604628, 2026-12-12) falló con ese `AccessDenied`
  por SCP. El bucket `na-u3-c50-a004-coord-39024d` sí se creó; los bloques `removed` con `destroy = false` lo retiraron
  del state **sin destruirlo**, y desde entonces lo administra el pipeline con `scripts/coord_bucket.sh`
  (`ensure` en el job *Apoyos* antes del plan; `destroy` tras el `apply -destroy`, exportando antes los eventos).
  Su nombre llega como `coord_bucket_name` desde la variable de repositorio `COORD_BUCKET`.
- **checkov:** se corrigió lo corregible; las omisiones restantes están justificadas en `.checkov.yaml`.
- **Azure:** no se implementó en U2; es una restricción heredada documentada y U3 no la afecta. No hay código Azure.
  El diseño v1 no implementado (root separado, provider, state, red, balanceador y escalado) y la separación
  verificable respecto del root AWS se documentan en [`docs/azure_contexto.md`](docs/azure_contexto.md)
  (Examen Transversal: solo documentación, sin credenciales, consultas ni despliegue).

## 11. Referencias

Amazon Web Services. (s. f.-a). *About the health checks for your Auto Scaling group*. Amazon EC2 Auto Scaling User
Guide. https://docs.aws.amazon.com/autoscaling/ec2/userguide/health-checks-overview.html

Amazon Web Services. (s. f.-b). *Health check grace period for an Auto Scaling group*. Amazon EC2 Auto Scaling User
Guide. https://docs.aws.amazon.com/autoscaling/ec2/userguide/health-check-grace-period.html

Amazon Web Services. (s. f.-c). *Instance maintenance policies*. Amazon EC2 Auto Scaling User Guide.
https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-maintenance-policy-overview-and-considerations.html

Amazon Web Services. (s. f.-d). *Manage detailed monitoring for your EC2 instances*. Amazon EC2 User Guide.
https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/manage-detailed-monitoring.html

Amazon Web Services. (s. f.-e). *Sticky sessions for your Application Load Balancer*. Elastic Load Balancing:
Application Load Balancers. https://docs.aws.amazon.com/elasticloadbalancing/latest/application/sticky-sessions.html

Amazon Web Services. (s. f.-f). *Target tracking scaling policies for Amazon EC2 Auto Scaling*. Amazon EC2 Auto
Scaling User Guide. https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html

Amazon Web Services. (s. f.-g). *Use the Instance Metadata Service to access instance metadata*. Amazon EC2 User
Guide. https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html

Amazon Web Services. (s. f.-h). *Suspend and resume Amazon EC2 Auto Scaling processes*. Amazon EC2 Auto Scaling User
Guide. https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-suspend-resume-processes.html

AWS Academy. (2025). *Learner Lab: Guía del estudiante* [Material de curso, actualizado el 24 de junio de 2025].

Bridgecrew. (s. f.). *Checkov documentation*. https://www.checkov.io/

Canonical. (s. f.). *User-data formats*. cloud-init documentation. https://docs.cloud-init.io/en/latest/explanation/format.html

HashiCorp. (s. f.-a). *base64gzip function*. Terraform Documentation.
https://developer.hashicorp.com/terraform/language/functions/base64gzip

HashiCorp. (s. f.-b). *templatefile function*. Terraform Documentation.
https://developer.hashicorp.com/terraform/language/functions/templatefile

HashiCorp. (s. f.-c). *Tests*. Terraform Documentation. https://developer.hashicorp.com/terraform/language/tests

HashiCorp. (s. f.-d). *Manage AWS Auto Scaling Groups*. Terraform Tutorials.
https://developer.hashicorp.com/terraform/tutorials/aws/aws-asg

HashiCorp. (s. f.-e). *The lifecycle meta-argument* (create_before_destroy). Terraform Documentation.
https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle

Instituto Profesional San Sebastián. (2026a). *Evaluación sumativa U3: Automatización de infraestructura con IaC
(IC106TICL)* [Material de curso no publicado].

Instituto Profesional San Sebastián. (2026b). *Portal Operacional NexoAndes U3, revisión 0.1.2* [Material de curso no
publicado; archivo README_U3.md].

Instituto Profesional San Sebastián. (2026c). *Red Aula U3: ejemplo docente en AWS* [Material de curso no publicado;
repositorio lab-red-aula-iac, rama feature/u3-red-aula].

Instituto Profesional San Sebastián. (2026d). *Examen Transversal Final: Automatización de infraestructura con IaC
(IC106TICL)* [Material de curso no publicado].

Instituto Profesional San Sebastián. (2026e). *Portal Operacional NexoAndes, Examen Transversal, ET 1.0.0* [Material de
curso no publicado; archivo docs/README_ET.md].

systemd. (s. f.). *systemd.service: ExecStartPre= y prefijo «+»*. freedesktop.org.
https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html

TFLint. (s. f.). *TFLint*. GitHub. https://github.com/terraform-linters/tflint
