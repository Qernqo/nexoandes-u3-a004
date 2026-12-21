# Análisis del cambio `et` — Examen Transversal Final (IC106TICL)

| Dato | Valor |
|---|---|
| Identidad | X = 4 · alumno a004 · curso c50 · prefijo `na-u3-c50-a004` (heredado, no se renombra) |
| Contexto de ejecución | AWS Academy Learner Lab · `us-east-1` (inventario también en `us-west-2`) · root `terraform/` |
| Commit de partida | `bdff18d` (tag `entrega-u3`; tag anotado `et-partida` → mismo commit, creado el 2026-12-21 00:47 UTC) |
| Build de la base | `070f55c` (último commit que modificó `terraform/`; lo calcula el pipeline) |
| Base restablecida | Run `50705785627` (2026-12-21, apply 01:21:53 UTC, «24 added»), **separado del cambio evaluado** |
| Estado observable de la base | 2 InService/Healthy (`i-0370898c435458a6f` us-east-1a, `i-0d542e4724136f990` us-east-1b), 2 destinos healthy, `/api/check` 6/6 HTTP 200 `functional=true`, `u3-0.1.2`, build `070f55c` (01:23:31–01:23:43 UTC) — `evidencias/20261221T012302Z_ET_base_restablecida_estado.txt` |
| Contexto Azure | Definición **no implementada en U2** (restricción heredada); solo documentación: `docs/azure_contexto.md` |

## 1. Requerimiento (5 puntos)

1. **Versión identificable:** publicar en AWS el Portal con `app_version = et` y `build` = commit desplegado
   (`build_ref`), usando el paquete docente `user_data_et.sh.tpl` (ET 1.0.0), por cambio de entradas y configuración
   reproducible, sin modificar máquinas a mano.
2. **Capacidad acotada:** base de 2 instancias healthy; ASG mínimo 2 y máximo 3; target tracking
   `ASGAverageCPUUtilization` con objetivo **40 %**, con periodo, calentamiento y observación declarados.
3. **Continuidad del cambio:** actualización por reemplazo con la estrategia heredada (U2), mismo endpoint (ALB y
   Target Group) y **≥ 2 destinos healthy** durante toda la actualización; versión final verificada y configuración
   recuperable conservada antes de empezar (`et-partida`).
4. **Operación posterior:** ensayo de demanda (2 → 3 → 2) y, por separado, ensayo de falla (A → B) con respuesta
   funcional de B identificada por el ALB.
5. **Contexto multi-cloud:** ejecución solo en AWS desde su root; Azure se revisa en código/documentación, sin
   credenciales, consultas, despliegue ni pruebas nuevas.

## 2. Impacto por componente

| Componente | Base (`et-partida`) | Cambio `et` | Clasificación |
|---|---|---|---|
| Variables root / `aws_portal` | `portal_version`, `cpu_target`, techos 5–300 s y 10–70 % | Nuevas `portal_package` (`u3`/`et`), `asg_release` (`""`/`et`); `cpu_target` 10–90; techos validados según paquete (u3: 5–300 s, 10–70 %; et: 5–600 s, 10–90 %) | Se modifica |
| `terraform.tfvars` | `u3-0.1.2`, `cpu_target = 25`, 300 s · 70 % · 2 | `portal_package = "et"`, `portal_version = "et"`, `asg_release = "et"`, `cpu_target = 40`, 600 s · 90 % · 2; min 2 / max 3 / reserva 2 **sin cambios** | Se modifica |
| Plantilla del Portal | `templates/user_data_u3.sh.tpl` (U3 0.1.2) | Se agrega `templates/user_data_et.sh.tpl` (ET 1.0.0, sin modificar); la U3 **se conserva** para el retorno | Se crea (et) / heredado (u3) |
| Configuración del Portal (`portal_config_b64`) | 16 claves, bucket y prefijo `na-u3-c50-a004/control/` | **Mismas claves, mismo bucket, prefijo y token** (ambos paquetes conviven durante el cambio); cambian `app_version`, `build`, `asg_name` y techos | Se modifica (valores) |
| Launch Template `na-u3-c50-a004-lt` | v1: U3, descripción U3 | Nueva versión (v2) con user data ET, descripción y tags `portal_package`/`portal_version`/`build_ref`; mismo ID | Se modifica (update in-place, versión nueva) |
| ASG | `na-u3-c50-a004-asg`, sin `create_before_destroy`, `min_elb_capacity = 0` | `na-u3-c50-a004-asg-et`, `lifecycle { create_before_destroy = true }`, `min_elb_capacity = 2` (si el Portal está habilitado), `wait_for_capacity_timeout = 15m`; salud ELB, gracia 300 s, warmup 180 s, mantenimiento 100/150 y sin `desired_capacity` **heredados** | Se reemplaza |
| Política target tracking | `na-u3-c50-a004-cpu-target`, objetivo 25 %, sobre el grupo base | Mismo nombre, objetivo **40 %**, sobre el grupo `et`; se recrea con el grupo (alarmas AlarmHigh/AlarmLow nuevas, administradas por AWS) | Se reemplaza |
| Alarmas informativas (UnHealthyHost, 5XX) | Por Target Group / ALB | Sin cambios (las dimensiones no dependen del ASG) | Heredado |
| Panel CloudWatch `na-u3-c50-a004-panel` | Dimensión `AutoScalingGroupName = …-asg`, texto U3 | Dimensión `…-asg-et`; texto con versión, paquete y objetivo 40 % | Se modifica (in-place) |
| Red, ALB, listener, Target Group, SG | `aws_network`, ALB y TG `na-u3-c50-a004-*` | **Sin cambios**: endpoint estable | Heredado |
| Bucket de coordinación | Pipeline (`coord_bucket.sh`, plan B U3) | Sin cambios; mismo bucket y token para u3 y et | Heredado |
| Pipeline `infra-u3.yml` | Resumen «Resultado U3», contexto con nombre fijo del ASG, `wait_stable.sh` | Resumen genérico «Resultado — versión <portal_version>»; contexto lee `asg_release`; tras el apply, `follow_replacement.sh` cuando cambia el nombre del ASG | Se modifica |
| Outputs | `compute` sin paquete | `compute` con `portal_package`, `portal_version`, `asg_name`, versión de la LT | Se modifica |
| Scripts (`scripts/`) | Nombre fijo `<prefijo>-asg` | Nombre del ASG dinámico (`asg_names`/`asg_name`), observación del reemplazo, `analyze_trial.py --mode update`, `--target-cpu` | Se modifica / se crea |
| Pruebas IaC | `tests/u3_plan.tftest.hcl` (objetivo 25) | Se mantiene con `portal_package = "u3"`, `asg_release = ""`; se agrega `tests/et_plan.tftest.hcl` (40 %, `-asg-et`, plantilla et, `min_elb_capacity`, `expect_failures`) | Se modifica / se crea |
| Contexto Azure | No implementado (U2) | Sin cambios; documentado en `docs/azure_contexto.md` | Heredado (documental) |

**Efecto de la Launch Template compartida.** El grupo base referencia la versión numérica fijada al crearlo (v1). Al
publicarse la v2, Terraform no modifica el grupo saliente (queda *deposed* hasta su destrucción): si ese grupo
lanzara una instancia durante la transición, seguiría siendo U3. Las instancias `et` provienen solo del grupo nuevo.

**Efecto en el Portal durante la coexistencia.** El panel del paquete (consultas `/api/status` y controles) rechaza
operar si existe otro ASG con capacidad deseada > 0 («Existe otro ASG con capacidad deseada»). Durante el reemplazo
coexisten dos grupos, por lo que el panel puede mostrar ese rechazo; **no** afecta `/health` ni `/api/check` (locales)
y no hay ensayos durante el cambio. Desaparece al retirarse el grupo base.

## 3. Alternativas comparadas

| Criterio | (a) Instance Refresh | (b) Solo nueva versión de la LT | (c) Azul/verde manual en dos PR | **Seleccionada: reemplazo de ASG (U2)** |
|---|---|---|---|---|
| Viabilidad | **Denegada por SCP** (`autoscaling:StartInstanceRefresh`; evidencia U2 run 44933633166 y restricción U3) | Viable, pero incompleta | Viable | Viable: estrategia ya ejecutada en U2 (`na-u2-c50-a004-asg-ltN`) |
| Reproducibilidad | — | Las instancias existentes siguen en U3 hasta que se reemplacen; exigiría terminar máquinas a mano (prohibido) | Dos planes y dos aplicaciones; el estado intermedio (dos grupos con carga) queda fuera del código final | Un PR, un plan, una aplicación; el resultado depende solo del código |
| Continuidad | — | Sin garantía de destinos `et` ni de ≥ 2 healthy | Alta: control explícito del corte | `min_elb_capacity = 2`: Terraform no retira el grupo base hasta que 2 instancias del grupo `et` están healthy en el **mismo** Target Group; drenaje de 30 s |
| Compatibilidad del bootstrap | — | — | Igual | Ambos paquetes leen la misma configuración (bucket, prefijo y token comunes); el nombre del ASG es entrada estable (sin ciclo) |
| Permisos | Denegado | Sin permisos nuevos | Sin permisos nuevos | Sin IAM nuevo (`LabInstanceProfile`); solo APIs de ASG/LT/ELB ya usadas |
| Costo y tiempo | — | Bajo | Dos ciclos de pipeline y de observación en la ventana de 6 h | Un ciclo; 4 instancias durante ≈ 5–10 min (≈ USD 0,02 adicional) |
| Capacidad temporal | — | — | 2 + 2 = 4 | 2 + 2 = 4 (peor caso 5 si el grupo saliente escalara; no hay carga durante el cambio) |
| Retorno | — | Nueva versión y reemplazo manual | Volver a enrutar al grupo anterior | `git revert` del PR → mismo mecanismo hacia `u3-0.1.2` (`asg_release = ""`); LT v1 y tag `et-partida` disponibles |

**Por qué la seleccionada satisface el requerimiento:** cambia solo entradas versionadas (paquete, versión, nombre del
grupo, objetivo y techos); el pipeline es el único controlador; el endpoint no cambia porque ALB, listener y Target
Group no se tocan; la condición de 2 destinos healthy del grupo nuevo es una precondición **del propio apply** antes
de destruir el grupo base; y el retorno usa el mismo mecanismo probado. La observación (`follow_replacement.sh`) sigue
el resultado real, porque el fin del apply no basta.

## 4. Conteo de capacidad (límite docente: 6 EC2 no terminadas, sumando regiones)

| Concepto | Valor | Fuente |
|---|---|---|
| EC2 ajenas | **0** (us-east-1: 0 · us-west-2: 0) | `evidencias/20261221T004727Z_preflight_base_examen.txt` (00:47 UTC, antes del restablecimiento) |
| Máximo del ASG | 3 | `terraform.tfvars` |
| Reserva de reemplazo | 2 | Mantenimiento 100/150 %, reemplazo por salud y transición del cambio |
| Regla | 0 + 3 + 2 = **5 ≤ 6** | Preflight `20261221T012348Z_preflight_base_restablecida.txt`: GO |
| Transición del cambio | 2 (base) + 2 (`et`) = **4** previstas; peor caso 5 | Sin carga ni falla durante el cambio |

`MaxSize` no concede cuota ni garantiza el conteo físico: el inventario se vuelve a consultar con `preflight.sh`
antes del cambio y de cada ensayo.

## 5. Cálculo de la carga (estimaciones de planificación, no mediciones)

| Escenario | CPU de la receptora | Media del grupo | Comparación con el objetivo 40 % |
|---|---|---|---|
| 2 procesos × 90 % en 1 instancia de 2 vCPU, 2 instancias | ≈ 90 % | ≈ (90 + ~2) / 2 ≈ **46 %** | > 40 %: AlarmHigh (3 × 1 min) → 2 → 3 |
| Misma carga con 3 instancias | ≈ 90 % | ≈ (90 + ~2 + ~2) / 3 ≈ **31 %** | < 40 %: no hay nuevo aumento (máximo 3) |
| Fin de la carga, 3 instancias | ≈ 1–2 % | ≈ 1–2 % | AlarmLow (15 × 1 min) → 3 → 2 |

AlarmLow se crea con un umbral del **90 % del objetivo (36 %)**, pero AWS lo ajusta después según el historial: en U3
pasó de 22,5 % a 17,5 % (70 % del objetivo), lo que con 40 % equivaldría a ≈ 28 %. Con 3 instancias bajo carga
(≈ 31 %) la reducción podría comenzar **antes** del fin de la carga si el umbral vigente es 36 % (31 < 36), o solo
después si es ≈ 28 % (31 > 28). En ambos casos el grupo no baja de 2 y, si redujera con carga, la media volvería a
≈ 46 % y AlarmHigh podría reactivar el aumento (oscilación). El plan registra el **umbral vigente** de AlarmLow antes
del ensayo y explica el resultado con él, sin cambiar los criterios.

La unidad systemd del paquete limita el servicio a `CPUQuota=190%`; el trabajo auxiliar del Portal también consume esa
cuota. Las cifras reales se toman de CloudWatch (`AWS/EC2 CPUUtilization`, periodo 60 s, monitoreo detallado).

## 6. Dependencias compartidas con Azure

No existen: el root `terraform/` no declara provider `azurerm`, no hay módulos ni variables compartidos con Azure y
no hay credenciales Azure en el pipeline. Evidencia y procedencia en `docs/azure_contexto.md` (grep sobre
`terraform/` y `.github/`). El cambio `et` no puede alterar Azure porque no hay definición Azure en código.

## 7. Riesgos y mitigaciones

| Riesgo | Mitigación |
|---|---|
| El grupo `et` no alcanza 2 healthy (bootstrap, PyPI, token) | El apply espera hasta 15 min y falla; el grupo base sigue atendiendo (no se destruye). Retorno declarado |
| La política se recrea con el grupo: ventana sin política | Breve y sin carga; la política nueva queda asociada al grupo `et` antes de retirar el base |
| Panel del Portal rechaza durante la coexistencia | Esperado; no afecta `/api/check`; no hay ensayos durante el cambio |
| Sesión del Learner Lab insuficiente | No iniciar el cambio con < 60 min; detener si < 45 min |
| Cambio de IP del operador | `OPERATOR_CIDR` se verifica antes del cambio; si cambia, se actualiza y se replanifica |
