# Análisis de la actualización por reemplazo de ASG

- Generado: 2026-12-21T03:07:08Z · versión esperada `et` · build `92c930e` · versión de partida `u3-0.1.2`
- Ventana analizada: 2026-12-21T02:58:29Z → 2026-12-21T03:06:49Z (8 min 20 s (500 s))
- Fuentes: `evidencias/20261221T015927Z_actualizacion_http.csv` · `evidencias/20261221T015928Z_actualizacion_aws.csv`
- Grupo nuevo: `asg-et` · grupo(s) base: `asg`
- IDs del grupo nuevo: i-00ab9e8f533f2d821, i-09f622c889d9365f6 · IDs base en el Target Group: i-0370898c435458a6f, i-0d542e4724136f990

## Marcas del reemplazo (hora de la muestra AWS que lo observó)

| Marca | Hecho | UTC | Δ desde u1 |
|---|---|---|---|
| u1 | Grupo nuevo observado | 2026-12-21T03:01:14Z | 0 |
| u2 | Primer destino nuevo healthy | 2026-12-21T03:02:14Z | 1 min 00 s (60 s) |
| u3 | Dos destinos nuevos healthy | 2026-12-21T03:02:14Z | 1 min 00 s (60 s) |
| u4 | Primer destino base en draining o retirado | 2026-12-21T03:02:29Z | 1 min 15 s (75 s) |
| u5 | Grupo base ausente y destinos solo nuevos (healthy) | 2026-12-21T03:03:44Z | 2 min 30 s (150 s) |

## Capacidad saludable

- Muestras AWS en la ventana: 34 · mínimo de destinos healthy: 2 (criterio ≥ 2)

## Respuestas HTTP (observador independiente)

- Peticiones en la ventana: 250 · 200 con functional=true: 250 · otras: 0
- Coexistencia: primera `et` 2026-12-21T03:02:11Z · última `u3-0.1.2` 2026-12-21T03:02:29Z
- Desde u5: 92 respuestas; 92 con `et`, build `92c930e` e ID del grupo nuevo (100.0 %)
- Hueco máximo HTTP: 2.0 s (tolerancia 7) · AWS: 15.0 s (tolerancia 30)

Distribución por minuto (respuestas por versión y backends que respondieron):

| minuto UTC | et | u3-0.1.2 | backends |
|---|---|---|---|
| 02:58 | 0 | 16 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 02:59 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:00 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:01 | 0 | 30 | i-0370898c435458a6f(u3-0.1.2) i-0d542e4724136f990(u3-0.1.2) |
| 03:02 | 19 | 11 | i-00ab9e8f533f2d821(et) i-0370898c435458a6f(u3-0.1.2) i-09f622c889d9365f6(et) i-0d542e4724136f990(u3-0.1.2) |
| 03:03 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:04 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:05 | 30 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |
| 03:06 | 24 | 0 | i-00ab9e8f533f2d821(et) i-09f622c889d9365f6(et) |

_La coexistencia de versiones entre u2 y u5 está permitida por el plan; la versión final se juzga desde u5. Que el apply termine no prueba el reemplazo: u5 se obtiene de la API._

## Criterios de aceptación (plan autorizado)

| Criterio | Resultado | Detalle |
|---|---|---|
| ≥ 2 destinos healthy en cada muestra AWS de la ventana | Cumple | mínimo 2; 0 muestras bajo el criterio |
| 0 respuestas no 200 o functional=false en la ventana | Cumple | 0 respuestas |
| Reemplazo concluido (u5: grupo base ausente, destinos solo nuevos y healthy) | Cumple | 2026-12-21T03:03:44Z |
| Final: 100 % `et` + build `92c930e` de IDs del grupo nuevo | Cumple | 92/92 |
| Identidad a004/c50/X esperada en las respuestas 200 | Cumple | 0 inesperadas |
| Cobertura de observación | Cumple | HTTP 2.0 s ≤ 7 · AWS 15.0 s ≤ 30 · borde HTTP 1.8 s |
| Sin intervención manual | Cumple | ninguna declarada |

## Veredicto: **ACEPTADO**

## Nota del operador (contexto fuera de la ventana declarada)

- La ventana analizada (02:58:29–03:06:49 UTC) corresponde al **tercer intento**: run 50717842646, PR #15, build `92c930e`, aprobado a las ~03:00 UTC. El apply empezó a las 03:00:29 y terminó a las 03:04:04 («Apply complete! Resources: 2 added, 2 changed, 2 destroyed»).
- Antes hubo dos intentos fallidos por una restricción del paquete ET 1.0.0:
  - Run 50711460265 (PR #13): permisos del venv, servicio en status=203/EXEC.
  - Run 50715311863 (PR #14): cloud-init 26.2 corrompió el multipart MIME.
  - En ambos el apply falló por `min_elb_capacity` sin retirar la base.
- Hubo **intervenciones manuales de contingencia**, todas antes de esta ventana:
  - Suspensión de `Launch` y `ReplaceUnhealthy` en el grupo `-asg-et` fallido (02:24:36 y 02:48:13 UTC) para no superar 6 EC2.
  - Retiro del grupo fallido con `delete-auto-scaling-group --force-delete` (02:32:48 y 02:54:03 UTC). El grupo base nunca se tocó.
- El análisis del período completo (01:59–03:06 UTC) está en `analisis_actualizacion_et_periodo_completo.md`.
