# Análisis del ensayo de falla y remediación automática

- Generado: 2026-12-21T03:59:07Z · afectada `i-00ab9e8f533f2d821` · sustituta `i-088c69e81d1ffe5c3`
- Fuentes: `evidencias/20261221T034629Z_falla_http.csv` · `evidencias/20261221T034631Z_falla_aws.csv` · `evidencias/20261221T035906Z_activities.csv`
- Instancias base en t0: i-00ab9e8f533f2d821, i-0d12ed9d819fd5722

## Cronología y tiempos

| Marca | Hecho | UTC | Δ desde t0 | Límite |
|---|---|---|---|---|
| t0 | Falla inyectada en i-00ab9e8f533f2d821 | 2026-12-21T03:50:05Z | 0 | — |
| t1 | Destino afectado no healthy (unhealthy) | 2026-12-21T03:50:31Z | 0 min 26 s (26 s) | ≤ 60 s |
| t2 | Actividad del ASG por salud | 2026-12-21T03:51:43Z | 1 min 38 s (98 s) | — |
| t3 | Sustituta i-088c69e81d1ffe5c3 InService | 2026-12-21T03:51:46Z | 1 min 41 s (101 s) | — |
| t4 | Sustituta healthy en el TG | 2026-12-21T03:52:46Z | 2 min 41 s (161 s) | — |
| t5 | Primera 200 functional=true de la sustituta | 2026-12-21T03:52:42Z | 2 min 37 s (157 s) | ≤ 600 s |
| t6 | Afectada ausente del ASG y del TG (wait_removed.sh) | 2026-12-21T03:55:50Z | 5 min 45 s (345 s) | — |

Actividad t2: «Launching a new EC2 instance: i-088c69e81d1ffe5c3» — causa: «At 2026-12-21T03:51:41Z an instance was launched in response to an unhealthy instance needing to be replaced.»

## Impacto

- Respuestas no 200 desde t0: 6 (i-00ab9e8f533f2d821: 6)
- De backends distintos de la afectada: 0
- Capacidad healthy mínima observada desde t0: 1
- Estado final: deseada 2 · healthy 2 · afectada ausente

## Respuestas HTTP (observador independiente)

- Peticiones analizadas: 376 · 200 con functional=true: 370 · otras: 6
- Hueco máximo HTTP: 2.0 s (tolerancia 7 s) · cadencia media 2.0 s
- Hueco máximo AWS: 15.0 s (tolerancia 30 s) · cadencia media 15.0 s

Distribución de respuestas 200 functional=true por backend:

| instance_id | respuestas |
|---|---|
| i-00ab9e8f533f2d821 | 53 |
| i-088c69e81d1ffe5c3 | 95 |
| i-0d12ed9d819fd5722 | 222 |

Respuestas distintas de 200/functional=true por backend:

| instance_id | n | códigos | primera | última |
|---|---|---|---|---|
| i-00ab9e8f533f2d821 | 6 | 503×6 | 2026-12-21T03:50:06Z | 2026-12-21T03:50:26Z |

_Un 200 de otra instancia durante la falla demuestra continuidad, no recuperación: t5 exige el ID de la sustituta. La alarma informativa no acredita la reparación._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| Detección: t1 − t0 ≤ 60 s | Cumple | 0 min 26 s (26 s) |
| Acción automática del ASG por salud (t2) | Cumple | Launching a new EC2 instance: i-088c69e81d1ffe5c3 |
| Recuperación funcional con la sustituta: t5 − t0 ≤ 600 s | Cumple | 2 min 37 s (157 s) |
| Capacidad final 2 healthy sin la afectada | Cumple | healthy 2 |
| Degradación solo en la afectada (o explicada) | Cumple | 0 no-200 de otros backends (explicados declarados: 0) |
| Identidad, versión y build esperados en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.002 s ≤ 7 · AWS 15.0 s ≤ 30 |
| Sin intervención manual | Cumple | ninguna declarada |

## Veredicto: **ACEPTADO**

## Notas del operador

- **Intento rechazado previo:** a las 03:48:40 UTC el Portal rechazó la solicitud con «Confirmacion de falla incorrecta»; el texto no coincidía exactamente con `FALLA <id>`. No hubo inyección: `/api/status` siguió con `trial: null` y todas las respuestas fueron 200. El ensayo válido es `a041489e-0f77-4d90-a321-0dd74fe7d8ee` (A = `i-00ab9e8f533f2d821`, t0 03:50:05).
- **Gracia:** A llevaba más de 300 s desde InService. Su actividad de lanzamiento terminó a las 03:04:22 UTC.
- **t5 aparece antes que t4:** t4 sale del observador AWS (muestras cada 15 s) y t5 del HTTP (cada 2 s). El ALB envió tráfico a B en cuanto la vio healthy, entre dos muestras AWS.
- **Mínimo de 1 destino healthy desde t0:** corresponde a la ventana prevista entre la detección (t1) y la incorporación de B (t4). Es la degradación tolerada por el plan: los 6 no-200 son todos de A. El servicio siguió respondiendo por `i-0d12ed9d819fd5722`.

- **Cierre:** el Portal respondió `{"closed": true, "trial_id": "a041489e-0f77-4d90-a321-0dd74fe7d8ee"}` (`CIERRE VERIFICADO`); `/api/status` → `trial: null` a las 04:04:38 UTC.
