output "policy_name" {
  description = "Nombre de la política target tracking."
  value       = aws_autoscaling_policy.cpu_target.name
}

output "policy" {
  description = "Configuración efectiva de la política (para revisión y pruebas IaC)."
  value = {
    type         = aws_autoscaling_policy.cpu_target.policy_type
    metric       = aws_autoscaling_policy.cpu_target.target_tracking_configuration[0].predefined_metric_specification[0].predefined_metric_type
    target_value = aws_autoscaling_policy.cpu_target.target_tracking_configuration[0].target_value
    scale_in     = !aws_autoscaling_policy.cpu_target.target_tracking_configuration[0].disable_scale_in
  }
}

output "alarm_names" {
  description = "Alarmas informativas creadas por Terraform (las de la política las crea AWS)."
  value       = [aws_cloudwatch_metric_alarm.unhealthy_hosts.alarm_name, aws_cloudwatch_metric_alarm.target_5xx.alarm_name]
}

output "informative_alarm_actions" {
  description = "Cantidad de acciones por alarma informativa (debe ser 0: alerta, no acción)."
  value = {
    for a in [aws_cloudwatch_metric_alarm.unhealthy_hosts, aws_cloudwatch_metric_alarm.target_5xx] :
    a.alarm_name => length(coalesce(a.alarm_actions, [])) + length(coalesce(a.ok_actions, [])) + length(coalesce(a.insufficient_data_actions, []))
  }
}

output "dashboard_name" {
  value = aws_cloudwatch_dashboard.panel.dashboard_name
}

output "dashboard_url" {
  description = "URL de consola del panel (sin ID de cuenta)."
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards/dashboard/${aws_cloudwatch_dashboard.panel.dashboard_name}"
}
