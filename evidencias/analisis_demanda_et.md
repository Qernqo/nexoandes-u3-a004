# Análisis del ensayo de demanda y autoescalamiento

- Generado: 2026-12-21T03:43:35Z · objetivo CPU 40.0 % · capacidad plan 2/3
- Fuentes: `evidencias/20261221T030953Z_demanda_http.csv` · `evidencias/20261221T030954Z_demanda_aws.csv` · `evidencias/20261221T034318Z_activities.csv` · `evidencias/20261221T034324Z_metricas.csv` · `evidencias/20261221T034326Z_alarmas.csv`
- Instancias base en d0: i-00ab9e8f533f2d821, i-09f622c889d9365f6

## Cronología

| Marca | Hecho | UTC | Δ desde d0 | Fuente |
|---|---|---|---|---|
| d0 | Inicio de carga | 2026-12-21T03:14:39Z | 0 | manual (respuesta del Portal) |
| d1 | CPU promedio > 40.0 % | 2026-12-21T03:15:00Z | 0 min 21 s (21 s) | metrics_export (45.24 %) |
| d2 | AlarmHigh → ALARM | 2026-12-21T03:18:20Z | 3 min 41 s (221 s) | alarm_history |
| d3 | Actividad «Launching» | 2026-12-21T03:18:30Z | 3 min 51 s (231 s) | Launching a new EC2 instance: i-0d12ed9d819fd5722 |
| d4 | Destino nuevo healthy (i-0d12ed9d819fd5722) | 2026-12-21T03:19:39Z | 5 min 00 s (300 s) | observe_aws |
| d5 | Fin de carga | 2026-12-21T03:24:39Z | 10 min 00 s (600 s) | manual / evento load_stopped |
| d6 | Actividad «Terminating» | 2026-12-21T03:39:21Z | 24 min 42 s (1482 s) | Terminating EC2 instance: i-09f622c889d9365f6 |
| d7 | Capacidad final estable = 2 | 2026-12-21T03:39:54Z | 25 min 15 s (1515 s) | observe_aws |

## Tiempos frente a lo esperado

| Indicador | Esperado (plan) | Observado | Lectura |
|---|---|---|---|
| Aumento (d3 − d0) | 4–8 min | 3 min 51 s (231 s) | fuera de lo esperado |
| Reducción (d6 − d5) | 15–20 min | 14 min 42 s (882 s) | fuera de lo esperado |
| Capacidad mín / máx (deseada) | 2 / 3 | 2 / 3 |  |

Identidades nuevas y si atendieron /api/check: i-0d12ed9d819fd5722 (263 respuestas 200)

## Respuestas HTTP (observador independiente)

- Peticiones analizadas: 1011 · 200 con functional=true: 1011 · otras: 0
- Hueco máximo HTTP: 2.0 s (tolerancia 7 s) · cadencia media 2.0 s
- Hueco máximo AWS: 16.0 s (tolerancia 30 s) · cadencia media 15.0 s

Distribución de respuestas 200 functional=true por backend:

| instance_id | respuestas |
|---|---|
| i-00ab9e8f533f2d821 | 404 |
| i-09f622c889d9365f6 | 344 |
| i-0d12ed9d819fd5722 | 263 |

_Escalamiento (criterios 1–4) y calidad funcional (5–7) se evalúan por separado; pocas respuestas no prueban un reparto porcentual exacto._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| Escalamiento atribuido a la política (d3 con causa de alarma) | Cumple | At 2026-12-21T03:18:20Z a monitor alarm TargetTracking-na-u3-c50-a004-asg-et-AlarmHigh-36202cf7-ffde-411b-a6e8-9318e2acd2bd in state ALARM triggered policy na-u |
| Capacidad máxima alcanzada = 3 | Cumple | máx. deseada observada 3 |
| Instancia nueva healthy que atiende /api/check | Cumple | i-0d12ed9d819fd5722: 263 |
| Reducción hasta el mínimo (2) | Cumple | d6 2026-12-21T03:39:21Z · d7 2026-12-21T03:39:54Z |
| Sin fallos HTTP fuera de lo explicado | Cumple | 0 no-200 (explicados declarados: 0) |
| Identidad, versión y build esperados en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.025 s ≤ 7 · AWS 16.0 s ≤ 30 |
| Sin cambios manuales de capacidad | Cumple | ninguno declarado |

## Veredicto: **ACEPTADO**

CIERRE_DEMANDA closed=true trial 3801dc66-afd3-48f6-abd9-775bb7ea0a72 registrado 2026-12-21T03:46:08Z
