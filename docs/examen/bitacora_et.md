# Bitácora del Examen Transversal: ejecuciones, errores, restricciones y decisiones (E01–E07)

Todas las horas son UTC del 2026-12-21. Las ejecuciones son runs de GitHub Actions `infra-u3-aws` en `Qernqo/nexoandes-u3-a004`.

## 1. Cronología

| Hora | Hecho | Fuente / ID |
|---|---|---|
| 00:42 | Inicio de la ventana de 6 h | — |
| 00:44–00:47 | Credenciales del Learner Lab, secrets, bucket del state nuevo `na-u3-c50-a004-tfstate-et-8562b1` (versionado, bloqueo público, AES256), variable `COORD_BUCKET` | `gh secret list` · `aws s3api` |
| 00:47 | Preflight previo: 0 EC2 en us-east-1 y us-west-2. Tag `et-partida` → `bdff18d` | `evidencias/20261221T004727Z_preflight_base_examen.txt` |
| 00:49–00:51 | **Error 1:** el plan de restablecimiento rechaza `coord_bucket_name = na-u3-c50-a004-coord-et-8aafc4` por la validación heredada `^…-coord-[a-z0-9]+$`, que no admite guiones en el sufijo | Run `50703357282` |
| 01:05 | **Decisión:** se cambia la variable a `na-u3-c50-a004-coord-et8aafc4` y se borra el bucket vacío creado por Apoyos. El código de la base no se toca | `aws s3api delete-bucket` · head-bucket 404 |
| 01:07 | Run de solo plan («24 to add») | Run `50705330346` |
| 01:11–01:22 | **Restablecimiento de la base** (ejecución separada del cambio): token cargado a las 01:16:25 (57 B, AES256); apply «24 added»; estable a las 01:22:29 | Run `50705785627` · `evidencias/20261221T012302Z_ET_base_restablecida_estado.txt` |
| 01:32–01:35 | PR #11: análisis, plan del cambio y contexto Azure (fijado antes del cambio) | PR #11 |
| 01:47–01:50 | PR #12: observación y análisis del reemplazo | PR #12 |
| 01:53–02:02 | PR #13: cambio IaC a `et` (controles 21/21, plan «2 add, 2 change, 2 destroy») | PR #13 · run `50710478154` |
| 01:59 | Preflight GO; observadores HTTP (2 s) y AWS (15 s) en marcha | `evidencias/20261221T0159*` |
| 02:05 | Autorización del apply del cambio | Run `50711460265` |
| 02:06–02:21 | **Error 2:** las instancias `et` no quedan healthy; el servicio `nexoandes-et` falla con `status=203/EXEC` (Permission denied en `/opt/nexoandes/venv/bin/python`). Causa: el paquete docente ET 1.0.0 no da permisos al venv, a diferencia de U3 0.1.2. El apply falla por `min_elb_capacity` sin retirar la base | `evidencias/20261221T021600Z_falla_bootstrap_et.txt` |
| 02:24:36 | **Contingencia:** el grupo fallido llega a 4 instancias y el inventario a 6 (el límite). Se suspenden `Launch` y `ReplaceUnhealthy` **solo en el grupo fallido** | `aws autoscaling suspend-processes` |
| 02:21–02:23 | Plan posterior al fallo: `-asg-et` *tainted*, `-asg` (base) *deposed* | Run `50713738128` |
| ~02:20 | Mensaje al docente redactado (permisos del venv y alternativas a, b y c); el operador decide continuar con una adaptación propia dentro de los límites del Lab | Hora de envío: [completar por el operador] |
| 02:29 | PR #14: primera adaptación (multipart MIME con drop-in de systemd) | PR #14 |
| 02:32:48 | **Contingencia:** se retira el grupo fallido (`delete-auto-scaling-group --force-delete`) para que el siguiente apply pueda crear `-asg-et` sin conflicto de nombre y sin superar 6 EC2 | Evidencia de la falla del bootstrap |
| 02:35–02:53 | **Error 3:** cloud-init 26.2 corrompe el multipart MIME (las partes 7bit con caracteres no ASCII se vuelven a codificar con `raw-unicode-escape`) y no se ejecuta ninguna parte. El apply falla de nuevo sin retirar la base | Run `50715311863` |
| 02:48:13 | **Contingencia:** suspensión de procesos en el grupo fallido | `suspend-processes` |
| 02:50 | PR #15: envoltorio bash ASCII (drop-in + plantilla intacta en base64/gzip con `exec`), verificado con cloud-init 26.2 local | PR #15 |
| 02:54:03 | **Contingencia:** retiro del grupo fallido | Evidencia de la falla del bootstrap |
| 03:00–03:04 | **Cambio aceptado:** u1 03:01:14 · u3 03:02:14 · u4 03:02:29 · u5 03:03:44 · «2 added, 2 changed, 2 destroyed» | Run `50717842646` · `evidencias/analisis_actualizacion_et.md` |
| 03:14–03:43 | **Ensayo de demanda** `3801dc66-…` (600 s · 90 % · 2): 2 → 3 a las 03:18:30 y 3 → 2 a las 03:39:21. ACEPTADO; cerrado | `evidencias/analisis_demanda_et.md` |
| 03:16 | Sesión del Learner Lab renovada (Start Lab, 4 h); credenciales y secrets actualizados | — |
| 03:48:40 | Solicitud de falla **rechazada** por el Portal (confirmación incorrecta); no hubo inyección | Respuesta del Portal |
| 03:50–03:59 | **Ensayo de falla** `a041489e-…`: A `i-00ab9e8f533f2d821` → B `i-088c69e81d1ffe5c3`, t1 26 s, t5 2 min 37 s. ACEPTADO | `evidencias/analisis_falla_et.md` |
| ~04:00 | Plan posterior: «No changes» | Run `50724859633` · `docs/examen/coherencia_post.md` |
| 04:04 | Ensayo de falla cerrado (`CIERRE VERIFICADO`); `trial: null` | `evidencias/analisis_falla_et.md` |
| 04:16 | Estado final antes de la limpieza: 2 instancias `et`/`92c930e` (`i-088c69e81d1ffe5c3`, `i-0d12ed9d819fd5722`), 6/6 `/api/check` 200 | `evidencias/20261221T041615Z_E07_antes_de_limpieza_estado.txt` |
| 04:19–04:25 | **Destroy autorizado** por pipeline: «0 to add, 0 to change, 24 to destroy» → «24 destroyed»; 7 eventos exportados; bucket de coordinación eliminado (04:24:34); `verify_cleanup.sh` sin recursos | Run `50727265021` |
| 04:26 | Verificación independiente desde la VM: sin recursos; 0 EC2 y 0 ASG en us-east-1 y us-west-2 | `evidencias/20261221T042800Z_E07_limpieza_verificada.txt` |
| 04:28:02 | Bucket del state del examen eliminado (58 objetos versionados); `head-bucket` → 404 | Ídem |

## 2. Restricciones y decisiones

| Restricción / error | Impacto | Decisión | Resultado |
|---|---|---|---|
| Validación heredada del nombre del bucket de coordinación | El restablecimiento no planifica | Ajustar la **variable** (no el código de la base) | Base restablecida desde `et-partida` sin cambios |
| Paquete ET 1.0.0 sin permisos del venv | El cambio no puede completarse con el artefacto tal cual | Avisar al docente; adaptación propia **sin modificar la plantilla** (drop-in `ExecStartPre=+` con las líneas de U3 0.1.2) | Corregido en el PR #15 |
| cloud-init 26.2 y MIME con caracteres no ASCII | La primera adaptación no se ejecuta | Diagnóstico en el código de cloud-init; prueba local con la misma versión; user data plano con envoltorio ASCII | Funciona; plantilla idéntica byte a byte |
| Límite de 6 EC2 con un grupo en bucle de reemplazo | Riesgo de superar el límite | Suspender `Launch`/`ReplaceUnhealthy` en el grupo fallido | Nunca se superaron 6 EC2 |
| Grupo fallido *tainted* con el mismo nombre que el siguiente intento | El apply siguiente fallaría por nombre duplicado; otro nombre llevaría a 7 EC2 | Retirar el grupo fallido (contingencia manual registrada) antes del merge | El apply resolvió el *deposed* sin editar el state |
| Sesión del Learner Lab | 1 h 30 min restantes antes de los ensayos | Start Lab durante la observación de la demanda | Sesión hasta ~07:15 UTC |
| Residuo preexistente `nexoandes-tfstate-04-ejau7dab` (state de una unidad anterior, sin objetos vigentes) | Ninguno sobre el examen | No modificarlo: es ajeno a esta ejecución; queda documentado | Pendiente de decisión del operador fuera del examen |

**Continuidad durante los tres intentos:** de 01:59 a 03:06, 2026 de 2026 respuestas HTTP 200 y como mínimo 2 destinos healthy en las 270 muestras (`evidencias/analisis_actualizacion_et_periodo_completo.md`). El servicio no se interrumpió.

## 3. Costo estimado (no facturado)

`m7i-flex.large` ≈ USD 0,096/h por instancia:

| Concepto | Instancia-hora | Costo estimado |
|---|---|---|
| Base (01:19 → cierre, ~3,5 h × 2 instancias) | ≈ 7 | ≈ USD 0,67 |
| Intentos fallidos (2 × ~25 min × 2–4 instancias) | ≈ 2,5 | ≈ USD 0,24 |
| Demanda y falla (instancia adicional ~25 min + sustituta) | ≈ 0,7 | ≈ USD 0,07 |
| ALB, monitoreo detallado, alarmas y S3 | — | ≈ USD 0,30 |
| **Total** | | **≈ USD 1,3** (dentro de los ≈ USD 2 previstos) |

Es una estimación; el saldo del Learner Lab se actualiza con retraso.
