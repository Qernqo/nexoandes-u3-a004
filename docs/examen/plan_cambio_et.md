# Plan del cambio `et` — aceptación, ensayos y contingencia (Examen Transversal Final)

| Dato | Valor |
|---|---|
| Identidad | X = 4 · alumno a004 · curso c50 · prefijo `na-u3-c50-a004` |
| Contexto | AWS Academy Learner Lab · `us-east-1` (inventario también en `us-west-2`) · root `terraform/` |
| Repositorio / partida | `Qernqo/nexoandes-u3-a004` · `et-partida` = `entrega-u3` = `bdff18d` (build base `070f55c`) |
| Endpoint | `http://na-u3-c50-a004-alb-1854518744.us-east-1.elb.amazonaws.com` (HTTP 80 solo desde `operator_cidrs`) |
| Versión y build esperados | `app_version = et` · `build` = `build_ref` que muestre el plan del push a `main` del PR `feat/et-version` |
| Estado | **Fijado antes del cambio** (se fusiona antes de la Fase 3 y **no se edita después**) |

Los criterios y tiempos de este documento se declaran antes de ejecutar. Los resultados se juzgan contra ellos; si
algo no se cumple se registra como tal y se aplica la contingencia, sin reinterpretar los criterios. Los tiempos son
estimaciones a partir de la publicación de métricas (60 s, monitoreo detallado), evaluación de alarmas, gracia de
salud (300 s), calentamiento (180 s) y chequeos del Target Group (10 s × 2).

## 1. Actualización por reemplazo de ASG (E03)

| Elemento | Plan |
|---|---|
| Controlador único | Pipeline `infra-u3-aws` (push a `main` del PR `feat/et-version`): plan → autorización → `terraform apply` del plan revisado. Sin acciones de consola sobre ASG, LT ni instancias |
| Mecanismo | Grupo nuevo `na-u3-c50-a004-asg-et` (`create_before_destroy`) registrado en el **mismo** Target Group; Terraform espera `min_elb_capacity = 2` destinos healthy del grupo nuevo y después destruye `na-u3-c50-a004-asg` (drenaje 30 s) |
| Observador HTTP | `scripts/observe_http.sh "$ENDPOINT" actualizacion` desde el equipo del operador: `GET /api/check` **cada 2 s, timeout 5 s, sin reintentos ni cookies**; registra hora UTC, código HTTP, `functional`, `id`, `app_version`, `build`, fase y versión del paquete |
| Observador AWS | `scripts/observe_aws.sh na-u3-c50-a004 actualizacion` **cada 15 s**: grupos (deseada, InService, healthy), instancias por grupo (ID, ciclo de vida, salud, versión de LT), destinos del Target Group (total/healthy y grupo de cada ID) y actividades |
| Seguimiento del reemplazo | `scripts/follow_replacement.sh na-u3-c50-a004 na-u3-c50-a004-asg na-u3-c50-a004-asg-et`: marcas **u1** grupo nuevo creado · **u2** primer destino nuevo healthy · **u3** dos destinos nuevos healthy · **u4** primer destino base en *draining* · **u5** grupo base ausente y destinos solo del grupo `et` |
| Ventana de observación | Desde **2 min antes de aprobar el apply** hasta **3 min después de u5** |
| Aceptación | (1) **≥ 2 destinos healthy en cada muestra** AWS de la ventana; (2) **0 respuestas no 200** y **0 `functional=false`** en la ventana; (3) al final (desde u5 + 3 min) **100 %** de las respuestas con `app_version = et` y el build esperado, de IDs que pertenecen al grupo `et`; (4) grupo base ausente y endpoint sin cambios; (5) cobertura: huecos HTTP ≤ 7 s y AWS ≤ 30 s, o declarados |
| Coexistencia | Permitida entre u2 y u5: respuestas `u3-0.1.2` y `et` mezcladas. Se registra la primera `et` y la última `u3-0.1.2` |
| Causas de detención | < 2 destinos healthy durante > 30 s; cualquier respuesta no 200 o `functional=false` atribuible al cambio; error del apply; sesión del Learner Lab < 45 min |
| Contingencia / retorno | Detener el avance y registrar. `git revert` del merge del PR en una rama `fix/et-retorno` → PR → plan → autorización → reemplazo de ASG hacia `u3-0.1.2` (`asg_release = ""`, `portal_package = "u3"`). Se comprueba el retorno con los mismos observadores y criterios (versión `u3-0.1.2`). Configuración recuperable: tag `et-partida` y versión previa de la Launch Template |
| Si el apply falla antes de u3 | El grupo base sigue atendiendo (Terraform no lo destruye). No se repite el apply a ciegas: se analiza la causa (bootstrap, token, permisos) y se decide entre corrección por PR o retorno |

## 2. Ensayo de demanda (E04)

| Elemento | Plan |
|---|---|
| Precondiciones | Reemplazo aceptado; 2 InService/healthy en `et`; `/api/status` sin ensayo abierto (`trial: null`); `preflight.sh` en GO; sesión ≥ 60 min |
| Generador (a autorizar) | **Generar carga** en **una** instancia (la que fija la afinidad del navegador): **600 s · 90 % · 2 procesos** |
| Relación carga ↔ señal | Estimación: receptora ≈ 90 %; media del grupo ≈ 46 % con 2 instancias (> 40 %) y ≈ 31 % con 3 |
| Señal y política | `ASGAverageCPUUtilization`, periodo 60 s (monitoreo detallado), estadística Average; target tracking objetivo **40 %**; AlarmHigh 3 × 1 min sobre 40 %; AlarmLow 15 × 1 min bajo el umbral vigente (al crearse, **36 %** = 90 % del objetivo; AWS puede ajustarlo y se registra el valor vigente antes de iniciar); calentamiento 180 s |
| Resultado esperado | Aumento **2 → 3 entre 4 y 8 min tras d0**; reducción **3 → 2 entre 15 y 20 min tras d5**. Observación hasta **3 min estables en 2** |
| Marcas | d0 inicio de carga · d1 primer dato CPU media > 40 % · d2 AlarmHigh en ALARM · d3 actividad «Launching» · d4 nueva instancia healthy · d5 fin de carga (`load_stopped`) · d6 AlarmLow en ALARM y actividad «Terminating» · d7 capacidad 2 estable |
| Aceptación | (1) aumento atribuido a la política en la actividad del ASG; (2) capacidad máxima 3 alcanzada y no superada; (3) la nueva instancia queda healthy y responde `/api/check` 200 `functional=true`, `et` y build esperados; (4) reducción automática hasta 2; (5) sin respuestas no 200 fuera de las explicadas; (6) identidad a004/c50/X=4; (7) huecos HTTP ≤ 7 s y AWS ≤ 30 s; (8) sin cambios manuales de capacidad ni de configuración |
| Detención | Sesión < 45 min, inventario > 6 o error de coordinación: **Detener carga**, no iniciar otro ensayo y registrar |
| Si no escala | Conservar el intento y analizar CPU individual vs. media, periodo y duración; revisar con el docente antes de repetir. No aumentar capacidad a mano ni pulsar repetidamente |
| Cierre | Con 2 healthy estables ≥ 3 min, `et` y build verificados: **Cerrar ensayo tras verificar** (`CIERRE VERIFICADO`) |

## 3. Ensayo de falla (E05)

| Elemento | Plan |
|---|---|
| Precondiciones | Ensayo de demanda cerrado; base 2 healthy en `et`; preflight GO; sesión ≥ 60 min; ningún cambio de configuración en curso |
| Instancia A | La receptora del navegador (ID confirmado en el Portal) con **> 300 s desde InService** según la actividad del ASG (no la hora de lanzamiento EC2) |
| Condición inyectada | **HTTP 503 persistente** en `/health` y `/api/check` (Iniciar falla controlada, `FALLA i-…`) |
| Detección | Destino de A unhealthy en ≈ 20–30 s (2 fallos × 10 s + timeout 5 s); límite **≤ 60 s** desde t0 |
| Remediación | ASG con salud ELB (gracia 300 s): retira A y lanza B |
| Marcas | t0 inyección · t1 destino A no healthy · t2 actividad del ASG por salud · t3 B InService · t4 B healthy · t5 primera respuesta 200 `functional=true` **con el ID de B**, `et` y build por el ALB · t6 A ausente del ASG y del Target Group |
| Aceptación | t1 − t0 ≤ 60 s; **t5 − t0 ≤ 10 min**; capacidad final 2 healthy sin A; B nuevo ID del grupo `et` |
| Degradación tolerada | Respuestas 503 **solo de A** hasta que su destino se marca unhealthy; se conservan y **no** se mezclan con la ventana de la actualización |
| Cierre | Tras t6 (`wait_removed.sh`) y 3 min estables: `CIERRE VERIFICADO` |
| Contingencia | Cualquier intervención manual se registra con su hora y se separa del resultado automático. No terminar A, no marcar salud a mano ni borrar el marcador |

## 4. Inventario, sesión y costo

| Concepto | Valor |
|---|---|
| Inventario | EC2 ajenas 0 + máx. 3 + reserva 2 = **5 ≤ 6**; transición del cambio 2 + 2 = 4 (peor caso 5). Se verifica con `preflight.sh` antes del cambio y de cada ensayo |
| Sesión | ≥ 60 min al iniciar el cambio o un ensayo; detención si < 45 min |
| Costo estimado | `m7i-flex.large` ≈ USD 0,096/h c/u: 2 instancias × ~5 h + transiciones y ensayos ≈ USD 1,2; más ALB, monitoreo detallado, alarmas y S3: **≈ USD 2 por la ventana**. Estimación, no consumo facturado |

## 5. Fuentes y registro

| Fuente | Cadencia / momento | Herramienta |
|---|---|---|
| Comprobación previa (GO / NO-GO) | Antes del cambio y de cada ensayo | `scripts/preflight.sh` |
| HTTP `/api/check` | 2 s, timeout 5 s, sin reintentos ni cookies | `scripts/observe_http.sh` |
| ASG, destinos, actividades | 15 s | `scripts/observe_aws.sh`, `scripts/follow_replacement.sh` |
| Métricas 60 s, historial de alarmas, actividades | Al cierre de cada ensayo | `metrics_export.sh`, `alarm_history.sh`, `activities.sh` |
| Análisis y veredicto | Al cierre | `analyze_trial.py --mode update | demand | fault --target-cpu 40` |
| Estado del proveedor | Base, tras cada etapa y final | `capture_state.sh` |

Horas en UTC; se distingue hora del dato (CloudWatch), del evento (actividad/Portal) y de la consulta. Los registros
enmascaran el ID de cuenta y nunca incluyen el token del operador.

## 6. Autorización docente

| Elemento a autorizar | Valor propuesto | Autorizado (sí / no / ajuste) |
|---|---|---|
| Estrategia de actualización | Reemplazo de ASG (`create_before_destroy`, `min_elb_capacity = 2`) | |
| Criterios de aceptación y retorno de la actualización | §1 | |
| Generador: duración · intensidad · procesos | 600 s · 90 % · 2 | |
| Política y objetivo | Target tracking CPU media 40 % | |
| Monitoreo detallado (costo) | Sí, 1 min | |
| Afinidad `lb_cookie` del ALB | Sí, 300 s | |
| Capacidad y reserva | 2 / 2 / 3 · reserva 2 | |
| Criterios de demanda y falla | §2 y §3 | |

| Docente | Fecha | Medio (correo / EVA) | Observaciones |
|---|---|---|---|
| | | | |
