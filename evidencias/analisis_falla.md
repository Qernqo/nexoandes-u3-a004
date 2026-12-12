# Análisis del ensayo de falla y remediación automática

- Generado: 2026-12-12T22:03:42Z · afectada `i-01f692e53ae5990bd` · sustituta `i-02c4d25089cccf05a`
- Fuentes: `20261212T215140Z_falla_http.csv` · `20261212T215141Z_falla_aws.csv` · `20261212T220330Z_activities.csv`
- Instancias base en t0: i-01f692e53ae5990bd, i-07964f278665379d2

## Cronología y tiempos

| Marca | Hecho | UTC | Δ desde t0 | Límite |
|---|---|---|---|---|
| t0 | Falla inyectada en i-01f692e53ae5990bd | 2026-12-12T21:53:37Z | 0 | — |
| t1 | Destino afectado no healthy (unhealthy) | 2026-12-12T21:53:56Z | 0 min 19 s (19 s) | ≤ 60 s |
| t2 | Actividad del ASG por salud | 2026-12-12T21:55:00Z | 1 min 23 s (83 s) | — |
| t3 | Sustituta i-02c4d25089cccf05a InService | 2026-12-12T21:55:11Z | 1 min 34 s (94 s) | — |
| t4 | Sustituta healthy en el TG | 2026-12-12T21:55:56Z | 2 min 19 s (139 s) | — |
| t5 | Primera 200 functional=true de la sustituta | 2026-12-12T21:56:00Z | 2 min 23 s (143 s) | ≤ 600 s |
| t6 | Afectada ausente del ASG y del TG (wait_removed.sh) | 2026-12-12T21:59:26Z | 5 min 49 s (349 s) | — |

Actividad t2: «Launching a new EC2 instance: i-02c4d25089cccf05a» — causa: «At 2026-12-12T21:54:58Z an instance was launched in response to an unhealthy instance needing to be replaced.»

## Impacto

- Respuestas no 200 desde t0: 4 (i-01f692e53ae5990bd: 4)
- De backends distintos de la afectada: 0
- Capacidad healthy mínima observada desde t0: 1
- Estado final: deseada 2 · healthy 2 · afectada ausente

## Respuestas HTTP (observador independiente)

- Peticiones analizadas: 355 · 200 con functional=true: 351 · otras: 4
- Hueco máximo HTTP: 2.0 s (tolerancia 7 s) · cadencia media 2.0 s
- Hueco máximo AWS: 15.0 s (tolerancia 30 s) · cadencia media 15.0 s

Distribución de respuestas 200 functional=true por backend:

| instance_id | respuestas |
|---|---|
| i-01f692e53ae5990bd | 29 |
| i-02c4d25089cccf05a | 113 |
| i-07964f278665379d2 | 209 |

Respuestas distintas de 200/functional=true por backend:

| instance_id | n | códigos | primera | última |
|---|---|---|---|---|
| i-01f692e53ae5990bd | 4 | 503×4 | 2026-12-12T21:53:38Z | 2026-12-12T21:53:50Z |

_Un 200 de otra instancia durante la falla demuestra continuidad, no recuperación: t5 exige el ID de la sustituta. La alarma informativa no acredita la reparación._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| Detección: t1 − t0 ≤ 60 s | Cumple | 0 min 19 s (19 s) |
| Acción automática del ASG por salud (t2) | Cumple | Launching a new EC2 instance: i-02c4d25089cccf05a |
| Recuperación funcional con la sustituta: t5 − t0 ≤ 600 s | Cumple | 2 min 23 s (143 s) |
| Capacidad final 2 healthy sin la afectada | Cumple | healthy 2 |
| Degradación solo en la afectada (o explicada) | Cumple | 0 no-200 de otros backends (explicados declarados: 0) |
| Identidad, versión y build esperados en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.003 s ≤ 7 · AWS 15.0 s ≤ 30 |
| Sin intervención manual | Cumple | ninguna declarada |

## Veredicto: **ACEPTADO**

