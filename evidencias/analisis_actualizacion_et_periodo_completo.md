# Análisis de la actualización por reemplazo de ASG

- Generado: 2026-12-21T03:07:18Z · versión esperada `et` · build `92c930e` · versión de partida `u3-0.1.2`
- Ventana analizada: 2026-12-21T01:59:27Z → 2026-12-21T03:06:57Z (67 min 30 s (4050 s))
- Fuentes: `evidencias/20261221T015927Z_actualizacion_http.csv` · `evidencias/20261221T015928Z_actualizacion_aws.csv`
- Grupo nuevo: `asg-et` · grupo(s) base: `asg`
- IDs del grupo nuevo: i-0012015f85c13747e, i-009134699bdac6255, i-00ab9e8f533f2d821, i-04bbf21a51337bbdc, i-0960f1aa1b20ecce1, i-09f622c889d9365f6, i-0ad62d4b407f5b2fd, i-0b0dbd0a63f8a8b03, i-0b98082e788019458, i-0e21936cb845d9f33 · IDs base en el Target Group: i-0370898c435458a6f, i-0d542e4724136f990

## Marcas del reemplazo (hora de la muestra AWS que lo observó)

| Marca | Hecho | UTC | Δ desde u1 |
|---|---|---|---|
| u1 | Grupo nuevo observado | 2026-12-21T02:06:13Z | 0 |
| u2 | Primer destino nuevo healthy | 2026-12-21T03:02:14Z | 56 min 01 s (3361 s) |
| u3 | Dos destinos nuevos healthy | 2026-12-21T03:02:14Z | 56 min 01 s (3361 s) |
| u4 | Primer destino base en draining o retirado | 2026-12-21T03:02:29Z | 56 min 16 s (3376 s) |
| u5 | Grupo base ausente y destinos solo nuevos (healthy) | 2026-12-21T03:03:44Z | 57 min 31 s (3451 s) |

## Capacidad saludable

- Muestras AWS en la ventana: 270 · mínimo de destinos healthy: 2 (criterio ≥ 2)

## Respuestas HTTP (observador independiente)

- Peticiones en la ventana: 2026 · 200 con functional=true: 2026 · otras: 0
- Coexistencia: primera `et` 2026-12-21T03:02:11Z · última `u3-0.1.2` 2026-12-21T03:02:29Z
- Desde u5: 97 respuestas; 97 con `et`, build `92c930e` e ID del grupo nuevo (100.0 %)
- Hueco máximo HTTP: 2.0 s (tolerancia 7) · AWS: 16.0 s (tolerancia 30)

Distribución por minuto (respuestas por versión y backends que respondieron):

| minuto UTC | et | u3-0.1.2 | backends |
|---|---|---|---|
| 01:59 | 0 | 17 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:00 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:01 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:02 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:03 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:04 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:05 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:06 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:07 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:08 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:09 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:10 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:11 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:12 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:13 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:14 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:15 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:16 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:17 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:18 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:19 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:20 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:21 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:22 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:23 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:24 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:25 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:26 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:27 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:28 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:29 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:30 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:31 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:32 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:33 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:34 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:35 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:36 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:37 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:38 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:39 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:40 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:41 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:42 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:43 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:44 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:45 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:46 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:47 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:48 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:49 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:50 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:51 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:52 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:53 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:54 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:55 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:56 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:57 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:58 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:59 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:00 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:01 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:02 | 19 | 11 | i-00ab9e8f533f2d821(et) i-0370898c435458a6f(u3-0.1.2) i-09f622c889d9365f6(et) i-0d542e4724136f990(u3-0.1.2) |
| 03:03 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:04 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:05 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:06 | 29 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |

_La coexistencia de versiones entre u2 y u5 está permitida por el plan; la versión final se juzga desde u5. Que el apply termine no prueba el reemplazo: u5 se obtiene de la API._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| ≥ 2 destinos healthy en cada muestra AWS de la ventana | Cumple | mínimo 2; 0 muestras bajo el criterio |
| 0 respuestas no 200 o functional=false en la ventana | Cumple | 0 respuestas |
| Reemplazo concluido (u5: grupo base ausente, destinos solo nuevos y healthy) | Cumple | 2026-12-21T03:03:44Z |
| Final: 100 % `et` + build `92c930e` de IDs del grupo nuevo | Cumple | 97/97 |
| Identidad a004/c50/X esperada en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.0 s ≤ 7 · AWS 16.0 s ≤ 30 |
| Sin intervención manual | **No cumple** | declarada por el operador |

## Veredicto: **NO ACEPTADO**

