# Módulo aws_monitoring: controlador de demanda (target tracking), alarmas
# informativas y panel CloudWatch del Portal U3.
#
# Alerta frente a acción:
#   - La política target tracking ES acción: ajusta la capacidad deseada del ASG.
#   - UnHealthyHostCount y HTTPCode_Target_5XX_Count son ALERTAS sin acciones: describen
#     el mismo síntoma que ya corrige la salud ELB del ASG; una segunda acción sobre la
#     misma condición podría provocar reemplazos duplicados.

locals {
  alarm_unhealthy_name = "${var.name_prefix}-unhealthy-hosts"
  alarm_5xx_name       = "${var.name_prefix}-target-5xx"
  dashboard_name       = "${var.name_prefix}-panel"

  # Dimensiones AWS/ApplicationELB por destino (TargetGroup + LoadBalancer).
  elb_dimensions = {
    TargetGroup  = var.target_group_arn_suffix
    LoadBalancer = var.alb_arn_suffix
  }
}

# ---------------------------------------------------------------------------
# Controlador de demanda: target tracking sobre la CPU promedio del grupo
# ---------------------------------------------------------------------------

# La política pertenece al grupo: si el ASG se reemplaza (asg_release), la política se recrea sobre el
# grupo nuevo (create_before_destroy, igual que el ASG) y AWS crea alarmas nuevas.
# AWS crea y administra dos alarmas para esta política (no se editan desde Terraform):
#   - TargetTracking-<asg>-AlarmHigh-<uuid>: 3 periodos de 1 min sobre el objetivo => +capacidad.
#   - TargetTracking-<asg>-AlarmLow-<uuid>: 15 periodos de 1 min bajo el 90 % del objetivo => -capacidad.
# Los periodos de 1 min requieren monitoreo detallado en la Launch Template (aws_portal).
resource "aws_autoscaling_policy" "cpu_target" {
  name                   = "${var.name_prefix}-cpu-target"
  autoscaling_group_name = var.asg_name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value     = var.cpu_target
    disable_scale_in = false
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Alarmas informativas (sin alarm_actions ni ok_actions: alerta, no acción)
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "unhealthy_hosts" {
  #checkov:skip=CKV_AWS_319:Alarma informativa sin acciones por diseño (alerta, no acción; la reparación la hace la salud ELB del ASG)
  alarm_name        = local.alarm_unhealthy_name
  alarm_description = "Informativa (sin acción): al menos un destino unhealthy durante 1 min. La reparación la hace el ASG con salud ELB."

  namespace   = "AWS/ApplicationELB"
  metric_name = "UnHealthyHostCount"
  dimensions  = local.elb_dimensions
  statistic   = "Maximum"
  period      = 60

  evaluation_periods  = 1
  datapoints_to_alarm = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "missing" # sin datos no es «saludable»

  actions_enabled = false
}

resource "aws_cloudwatch_metric_alarm" "target_5xx" {
  #checkov:skip=CKV_AWS_319:Alarma informativa sin acciones por diseño (alerta, no acción; la reparación la hace la salud ELB del ASG)
  alarm_name        = local.alarm_5xx_name
  alarm_description = "Informativa (sin acción): al menos una respuesta 5XX de los destinos en 1 min."

  namespace   = "AWS/ApplicationELB"
  metric_name = "HTTPCode_Target_5XX_Count"
  dimensions  = local.elb_dimensions
  statistic   = "Sum"
  period      = 60

  evaluation_periods  = 1
  datapoints_to_alarm = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching" # sin solicitudes con error no se publica el punto

  actions_enabled = false
}

# ---------------------------------------------------------------------------
# Panel CloudWatch
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_dashboard" "panel" {
  dashboard_name = local.dashboard_name

  dashboard_body = jsonencode({
    start          = "-PT3H"
    periodOverride = "inherit"
    widgets = [
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 4
        properties = {
          markdown = join("\n", [
            "## Portal NexoAndes · ${var.name_prefix} · versión **${var.portal_version}** (paquete ${var.portal_package}) · grupo `${var.asg_name}`",
            "**Fuentes:** AWS/EC2 (CPU por AutoScalingGroupName), AWS/AutoScaling (capacidad del grupo), AWS/ApplicationELB (salud, solicitudes y errores por TargetGroup/LoadBalancer).",
            "**Unidades y periodo:** CPU en %, conteos en unidades; todos los gráficos con periodo **60 s** (monitoreo detallado de EC2 y métricas del grupo cada minuto).",
            "**Política:** target tracking `ASGAverageCPUUtilization` con objetivo **${var.cpu_target} %** (AlarmHigh 3 × 1 min; AlarmLow 15 × 1 min bajo el 90 % del objetivo al crearse; AWS puede ajustar ese umbral). Salud ELB del ASG: reemplazo de destinos unhealthy (`/health`).",
            "**Lectura:** «sin datos» no equivale a 0 % ni a saludable. Las alarmas UnHealthyHosts y Target5XX son informativas (sin acciones).",
          ])
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 4
        width  = 12
        height = 7
        properties = {
          title   = "Demanda: CPU del grupo (%)"
          region  = var.aws_region
          view    = "timeSeries"
          stacked = false
          period  = 60
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name, { stat = "Average", label = "CPU promedio" }],
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name, { stat = "Maximum", label = "CPU máxima" }],
          ]
          yAxis = { left = { min = 0, max = 100, label = "%" } }
          annotations = {
            horizontal = [{ label = "Objetivo ${var.cpu_target} %", value = var.cpu_target }]
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 4
        width  = 12
        height = 7
        properties = {
          title   = "Capacidad del grupo (instancias)"
          region  = var.aws_region
          view    = "timeSeries"
          stacked = false
          period  = 60
          stat    = "Maximum"
          metrics = [
            ["AWS/AutoScaling", "GroupDesiredCapacity", "AutoScalingGroupName", var.asg_name, { label = "Deseada" }],
            ["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.asg_name, { label = "InService" }],
            ["AWS/AutoScaling", "GroupTotalInstances", "AutoScalingGroupName", var.asg_name, { label = "Total" }],
            ["AWS/AutoScaling", "GroupMinSize", "AutoScalingGroupName", var.asg_name, { label = "Mínimo" }],
            ["AWS/AutoScaling", "GroupMaxSize", "AutoScalingGroupName", var.asg_name, { label = "Máximo" }],
          ]
          yAxis = { left = { min = 0, label = "instancias" } }
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 11
        width  = 8
        height = 7
        properties = {
          title   = "Salud del Target Group (destinos)"
          region  = var.aws_region
          view    = "timeSeries"
          stacked = false
          period  = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { stat = "Minimum", label = "Healthy (mín.)" }],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { stat = "Maximum", label = "Unhealthy (máx.)" }],
          ]
          yAxis = { left = { min = 0, label = "destinos" } }
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 11
        width  = 8
        height = 7
        properties = {
          title   = "Tráfico y errores (conteo por minuto)"
          region  = var.aws_region
          view    = "timeSeries"
          stacked = false
          period  = 60
          stat    = "Sum"
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { label = "Solicitudes" }],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "TargetGroup", var.target_group_arn_suffix, "LoadBalancer", var.alb_arn_suffix, { label = "5XX destinos" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "5XX del ALB" }],
          ]
          yAxis = { left = { min = 0, label = "conteo" } }
        }
      },
      {
        # El widget de alarmas exige ARN; se referencian (nunca un ID de cuenta literal).
        type   = "alarm"
        x      = 16
        y      = 11
        width  = 8
        height = 7
        properties = {
          title  = "Alarmas informativas (sin acciones)"
          alarms = [aws_cloudwatch_metric_alarm.unhealthy_hosts.arn, aws_cloudwatch_metric_alarm.target_5xx.arn]
        }
      },
    ]
  })
}
