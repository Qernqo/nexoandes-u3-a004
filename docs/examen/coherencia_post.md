# Coherencia posterior: código, state y entorno (E06)

| Dato | Valor |
|---|---|
| Ejecución | Run `50724859633` · `workflow_dispatch` · `operation = plan` (solo plan, sin apply) |
| Hora | 2026-12-21, ~04:00 UTC, **después** de cerrar los ensayos de demanda y de falla |
| Commit evaluado | `main` en `2b2ccba` (merge del PR #15) · build `92c930e` |
| Contexto | Root `terraform/` · provider `hashicorp/aws` · us-east-1 · backend S3 `na-u3-c50-a004-tfstate-et-8562b1` (`use_lockfile`) |
| Evidencia | `evidencias/20261221T040000Z_plan_posterior_run50724859633.txt` |

## 1. Resultado del plan

```text
module.portal.aws_autoscaling_group.portal: Refreshing state... [id=na-u3-c50-a004-asg-et]
module.monitoring.aws_autoscaling_policy.cpu_target: Refreshing state... [id=na-u3-c50-a004-cpu-target]
...
No changes. Your infrastructure matches the configuration.
```

## 2. Interpretación

| Elemento | Código | State tras el refresh | Entorno (AWS) | Lectura |
|---|---|---|---|---|
| ASG `na-u3-c50-a004-asg-et` | `min_size = 2`, `max_size = 3`, **sin `desired_capacity`** | Deseada 2 | Deseada 2. Pasó por 2 → 3 → 2 en la demanda, y por 2 → 3 (lanzar antes de terminar) → 2 en la falla | Ajustes **legítimos del controlador** (política target tracking y salud ELB). Terraform no declara la deseada, así que no los ve como diferencia ni los deshace |
| Instancias del grupo | No se declaran (las crea el ASG) | — | `i-0d12ed9d819fd5722` (escalamiento) e `i-088c69e81d1ffe5c3` (sustituta B) | Que los IDs cambien es el comportamiento esperado de la infraestructura inmutable; no es deriva |
| Política `cpu_target` | Objetivo 40 % | 40 % | 40 % | Coherente |
| Alarmas AlarmHigh/AlarmLow | No se declaran (AWS las administra para la política) | — | Umbral bajo 28 % (70 % del objetivo, ajustado por AWS) | Las gestiona AWS: no son deriva del código |
| Launch Template | Versión con el envoltorio ET (build `92c930e`) | `latest_version = 4` | v1 (U3), v2 y v3 (intentos fallidos) y v4 (vigente, por defecto) | Coherente. Las versiones previas quedan como configuración recuperable |
| ALB, Target Group, red, SG | Sin cambios desde la partida | Igual | Igual (mismo DNS de endpoint) | Endpoint estable durante todo el examen |
| Contingencias manuales | — | — | Grupos `-asg-et` fallidos suspendidos y eliminados a las 02:24, 02:32, 02:48 y 02:54 UTC (ver `bitacora_et.md`) | No dejaron residuos: el apply del run 50717842646 creó el grupo vigente y destruyó el objeto *deposed* de la base; el plan posterior no muestra recursos huérfanos ni *deposed* |

## 3. Decisión

- **No se aplica ningún plan posterior.** El plan no propone cambios. Si mostrara diferencias de capacidad causadas por la política o por la salud ELB, tampoco se aplicaría para deshacer un ajuste operativo legítimo.
- **No hay cambios accidentales:** ningún recurso declarado difiere de su configuración.
- **El state no se editó:** no hubo `state rm`, `mv`, `import` ni `untaint`. El *tainted* y el *deposed* de los intentos fallidos los resolvió el propio Terraform en el apply siguiente, después de retirar en AWS el grupo fallido que bloqueaba el nombre.

## 4. Alcance de la conclusión

El plan compara el código con lo que Terraform administra. No verifica la salud funcional del Portal: eso se acreditó por separado con los observadores HTTP (`/api/check`) y con la API de ASG y del Target Group, en `analisis_*_et.md`.
