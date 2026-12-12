# Análisis del ensayo de demanda y autoescalamiento

- Generado: 2026-12-12T21:41:59Z · objetivo CPU 25.0 % · capacidad plan 2/3
- Fuentes: `20261212T204619Z_demanda_http.csv` · `20261212T204621Z_demanda_aws.csv` · `20261212T214144Z_activities.csv` · `20261212T214149Z_metricas.csv` · `20261212T214150Z_alarmas.csv`
- Instancias base en d0: i-01f692e53ae5990bd, i-07964f278665379d2

## Cronología

| Marca | Hecho | UTC | Δ desde d0 | Fuente |
|---|---|---|---|---|
| d0 | Inicio de carga | 2026-12-12T21:10:38Z | 0 | manual (respuesta del Portal) |
| d1 | CPU promedio > 25.0 % | 2026-12-12T21:11:00Z | 0 min 22 s (22 s) | metrics_export (26.25 %) |
| d2 | AlarmHigh → ALARM | 2026-12-12T21:14:41Z | 4 min 03 s (243 s) | alarm_history |
| d3 | Actividad «Launching» | 2026-12-12T21:14:47Z | 4 min 09 s (249 s) | Launching a new EC2 instance: i-0ee0eb9c0152911b3 |
| d4 | Destino nuevo healthy (i-0ee0eb9c0152911b3) | 2026-12-12T21:15:37Z | 4 min 59 s (299 s) | observe_aws |
| d5 | Fin de carga | 2026-12-12T21:15:38Z | 5 min 00 s (300 s) | manual / evento load_stopped |
| d6 | Actividad «Terminating» | 2026-12-12T21:31:12Z | 20 min 34 s (1234 s) | Terminating EC2 instance: i-0ee0eb9c0152911b3 |
| d7 | Capacidad final estable = 2 | 2026-12-12T21:31:52Z | 21 min 14 s (1274 s) | observe_aws |

## Tiempos frente a lo esperado

| Indicador | Esperado (plan) | Observado | Lectura |
|---|---|---|---|
| Aumento (d3 − d0) | 4–8 min | 4 min 09 s (249 s) | dentro |
| Reducción (d6 − d5) | 15–20 min | 15 min 34 s (934 s) | dentro |
| Capacidad mín / máx (deseada) | 2 / 3 | 2 / 3 |  |

Identidades nuevas y si atendieron /api/check: i-0ee0eb9c0152911b3 (158 respuestas 200)

## Respuestas HTTP (observador independiente)

- Peticiones analizadas: 1659 · 200 con functional=true: 1659 · otras: 0
- Hueco máximo HTTP: 2.0 s (tolerancia 7 s) · cadencia media 2.0 s
- Hueco máximo AWS: 16.0 s (tolerancia 30 s) · cadencia media 15.0 s

Distribución de respuestas 200 functional=true por backend:

| instance_id | respuestas |
|---|---|
| i-01f692e53ae5990bd | 750 |
| i-07964f278665379d2 | 751 |
| i-0ee0eb9c0152911b3 | 158 |

_Escalamiento (criterios 1–4) y calidad funcional (5–7) se evalúan por separado; pocas respuestas no prueban un reparto porcentual exacto._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| Escalamiento atribuido a la política (d3 con causa de alarma) | Cumple | At 2026-12-12T21:14:41Z a monitor alarm TargetTracking-na-u3-c50-a004-asg-AlarmHigh-9c4952fb-2606-4a1c-826d-6ff63e3df550 in state ALARM triggered policy na-u3-c |
| Capacidad máxima alcanzada = 3 | Cumple | máx. deseada observada 3 |
| Instancia nueva healthy que atiende /api/check | Cumple | i-0ee0eb9c0152911b3: 158 |
| Reducción hasta el mínimo (2) | Cumple | d6 2026-12-12T21:31:12Z · d7 2026-12-12T21:31:52Z |
| Sin fallos HTTP fuera de lo explicado | Cumple | 0 no-200 (explicados declarados: 0) |
| Identidad, versión y build esperados en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.006 s ≤ 7 · AWS 16.0 s ≤ 30 |
| Sin cambios manuales de capacidad | Cumple | ninguno declarado |

## Veredicto: **ACEPTADO**

