# Plan de ensayos U3 — NexoAndes · Portal Operacional en AWS

| Dato | Valor |
|---|---|
| Identidad | X = 4 · alumno a004 · curso c50 · prefijo `na-u3-c50-a004` |
| Contexto | AWS Academy Learner Lab · `us-east-1` (inventario también en `us-west-2`) |
| Repositorio / commit del plan | `Qernqo/nexoandes-u3-a004` · commit de este archivo (anterior a los ensayos) |
| Portal | Paquete docente 0.1.2 · `app_version = u3-0.1.2` · build = último commit que tocó `terraform/` |
| Endpoint | DNS del ALB `na-u3-c50-a004-alb` (HTTP 80 solo desde la IP /32 del operador y, opcional, CloudShell) |
| Estado | **Propuesto — pendiente de autorización docente** |

Este plan se fija **antes** de ejecutar los ensayos. La aceptación se juzga con los criterios aquí declarados, no con
los resultados esperados. Los tiempos son estimaciones.

## 1. Capacidad y límites

| Parámetro | Valor | Justificación |
|---|---|---|
| Capacidad inicial · mínima · máxima | 2 · 2 · 3 | Una instancia por zona (us-east-1a, us-east-1b); una adicional por demanda |
| Reserva de reemplazo | 2 | Mantenimiento «lanzar antes de terminar» (mín. 100 %, máx. 150 %) |
| Inventario | EC2 ajenas 0 + máx 3 + reserva 2 = 5 ≤ 6 | Límite docente por cuenta, sumando us-east-1 y us-west-2, incluidas detenidas |
| Instancia | `m7i-flex.large` (2 vCPU, 8 GiB, sin créditos) en us-east-1a y us-east-1b | Validada en el ejemplo docente; sostiene la carga de 300 s sin depender de créditos |
| Monitoreo | Detallado (1 min) en la Launch Template | La política evalúa periodos de 60 s; con 5 min la carga de 300 s no alcanzaría a evaluarse |
| Afinidad del ALB | `lb_cookie`, 300 s | La consulta y el POST del navegador llegan a la misma instancia; el observador sin cookies mide el reparto real |
| Sesión | ≥ 60 min disponibles al iniciar cada ensayo | Prueba, observación, contingencia y cierre |
| Costo estimado | ≈ USD 0,096/h por instancia (2 en base, hasta 5 en un reemplazo) + ALB, monitoreo detallado y alarmas ≈ USD 1–1,5 por sesión de 2,5 h | Contrastar con el saldo del laboratorio (se actualiza con retraso) |

## 2. Ensayo de demanda (autoescalamiento)

| Elemento | Plan |
|---|---|
| Generador | Botón **Generar carga** del Portal en **una** instancia (la fijada por la afinidad del navegador): **300 s · 70 % · 2 procesos** (techos del paquete) |
| Relación carga ↔ señal | 2 procesos al 70 % ≈ 70 % de esa instancia de 2 vCPU; promedio del grupo ≈ (70 + 2) / 2 ≈ 36 % con 2 instancias (> 25 %) y ≈ 25 % con 3 |
| Señal y política | CPU promedio del grupo (`ASGAverageCPUUtilization`), periodo 60 s; target tracking con objetivo **25 %**; AlarmHigh 3 de 3 min; AlarmLow 15 de 15 min bajo 22,5 %; calentamiento 180 s |
| Resultado esperado | Aumento 2 → 3 entre **4 y 8 min** tras d0; reducción 3 → 2 entre **15 y 20 min** tras d5 |
| Marcas | d0 inicio de carga · d1 CPU > 25 % · d2 AlarmHigh ALARM · d3 actividad «Launching» · d4 nueva instancia healthy · d5 fin de carga (`load_stopped`) · d6 AlarmLow y «Terminating» · d7 capacidad final 2 estable |
| Aceptación | (1) actividades del ASG atribuidas a la política; (2) capacidad máxima 3 alcanzada; (3) la nueva instancia queda healthy y responde `/api/check` 200 `functional=true`; (4) reducción hasta el mínimo 2; (5) sin respuestas no 200 fuera de lo explicado; (6) identidad a004/c50/X=4, `u3-0.1.2` y build esperados; (7) cobertura: hueco HTTP ≤ 7 s y AWS ≤ 30 s; (8) sin cambios manuales de capacidad |
| Detención | Sesión < 45 min, inventario > 6, bootstrap fallido o Portal sin token: **Detener carga**, no iniciar otro ensayo y registrar |
| Si no escala | Conservar el intento, analizar CPU individual vs. promedio, periodo y duración, y revisar el plan con el docente antes de repetir. No subir la capacidad a mano |

## 3. Ensayo de falla (remediación automática)

| Elemento | Plan |
|---|---|
| Recurso | La instancia que responde al navegador (ID confirmado en el Portal), con **más de 300 s desde InService** según la actividad del ASG (la hora de lanzamiento EC2 no sirve como prueba) |
| Precondiciones | Ensayo de demanda cerrado; base restablecida: 2 healthy, deseada 2, miembros = deseada (exigido por el Portal 0.1.2, que además pide ≥ 2 miembros); preflight en GO |
| Condición inyectada | **HTTP 503 persistente en `/health` y `/api/check`** (Iniciar falla controlada, confirmación `FALLA i-…`) |
| Detección | Destino unhealthy en ≈ 20–30 s (2 fallos × 10 s + timeout) |
| Controlador y acción | ASG con salud ELB (gracia 300 s): retira la instancia y lanza una sustituta |
| Marcas | t0 inyección · t1 destino afectado no healthy · t2 actividad del ASG por salud · t3 sustituta InService · t4 sustituta healthy · t5 primera 200 `functional=true` de la sustituta · t6 afectada ausente del ASG y del Target Group |
| Límites | **t1 − t0 ≤ 60 s** · **t5 − t0 ≤ 10 min** · capacidad final 2 healthy sin la afectada |
| Degradación tolerada | Respuestas 503 **solo de la afectada** hasta que el destino se marca unhealthy (≈ 30 s) |
| Cierre | Solo cuando la afectada ya no figura en el ASG ni en el Target Group (t6, `wait_removed.sh`) y tras 3 min estables |
| Contingencia | Cualquier intervención manual se registra con su hora y se separa del resultado automático. No terminar la instancia, no marcar salud a mano ni borrar el marcador |

## 4. Registro y fuentes

| Fuente | Cadencia / momento | Herramienta |
|---|---|---|
| Comprobación previa (GO / NO-GO) | Antes de cada ensayo | `scripts/preflight.sh` |
| Observador HTTP `/api/check` | Cada 2 s, timeout 5 s, sin reintentos ni cookies | `scripts/observe_http.sh` (PC del operador) |
| Observador AWS (ASG, destinos, CPU, alarmas, actividad) | Cada 15 s | `scripts/observe_aws.sh` |
| Actividades del ASG, métricas 60 s e historial de alarmas | Al cierre de cada ensayo | `activities.sh`, `metrics_export.sh`, `alarm_history.sh` |
| Retiro de la afectada (t6) | Ensayo de falla | `wait_removed.sh` |
| Análisis y veredicto | Al cierre | `analyze_trial.py` con estos criterios |
| ID de ensayo y eventos del Portal | Respuesta del Portal; export S3 `control/events/` sin `operator.json` | Portal · pipeline destroy |
| Estado del proveedor | Base, tras cada ensayo y estado final | `capture_state.sh` |

Todas las horas en UTC. Los registros enmascaran el ID de cuenta y nunca incluyen el token del operador.

## 5. Autorización docente

| Elemento a autorizar | Valor propuesto | Autorizado (sí / no / ajuste) |
|---|---|---|
| Generador: duración · intensidad · procesos | 300 s · 70 % · 2 | |
| Política y objetivo | Target tracking CPU promedio 25 % | |
| Monitoreo detallado (costo) | Sí, 1 min | |
| Afinidad `lb_cookie` del ALB | Sí, 300 s | |
| Capacidad y reserva | 2 / 2 / 3 · reserva 2 | |
| Criterios de aceptación y límites | §2 y §3 | |

| Docente | Fecha | Medio (correo / EVA) | Observaciones |
|---|---|---|---|
| | | | |
