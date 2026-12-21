output "alb_dns_name" {
  value = aws_lb.portal.dns_name
}

output "alb_arn" {
  value = aws_lb.portal.arn
}

output "alb_arn_suffix" {
  description = "Dimensión LoadBalancer de las métricas AWS/ApplicationELB."
  value       = aws_lb.portal.arn_suffix
}

output "target_group_arn" {
  value = aws_lb_target_group.portal.arn
}

output "target_group_arn_suffix" {
  description = "Dimensión TargetGroup de las métricas AWS/ApplicationELB."
  value       = aws_lb_target_group.portal.arn_suffix
}

output "asg_name" {
  value = aws_autoscaling_group.portal.name
}

output "launch_template_id" {
  value = aws_launch_template.portal.id
}

output "launch_template_version" {
  value = aws_launch_template.portal.latest_version
}

output "min_size" {
  description = "Mínimo efectivo (0 en etapa 1)."
  value       = local.effective_min_size
}

output "max_size" {
  description = "Máximo efectivo (0 en etapa 1)."
  value       = local.effective_max_size
}

output "user_data_b64_bytes" {
  description = "Tamaño del user data en base64 (gzip). Límite: 21848."
  value       = length(local.user_data_b64)
}

# Configuración efectiva para revisión y pruebas IaC (terraform test solo lee salidas de módulos).
output "asg_settings" {
  description = "Salud, gracia, calentamiento y mantenimiento del ASG."
  value = {
    health_check_type         = aws_autoscaling_group.portal.health_check_type
    health_check_grace_period = aws_autoscaling_group.portal.health_check_grace_period
    default_instance_warmup   = aws_autoscaling_group.portal.default_instance_warmup
    min_healthy_percentage    = aws_autoscaling_group.portal.instance_maintenance_policy[0].min_healthy_percentage
    max_healthy_percentage    = aws_autoscaling_group.portal.instance_maintenance_policy[0].max_healthy_percentage
    min_elb_capacity          = aws_autoscaling_group.portal.min_elb_capacity
    wait_for_capacity_timeout = aws_autoscaling_group.portal.wait_for_capacity_timeout
  }
}

output "user_data_parts" {
  description = "Partes del user data entregadas a cloud-init (la plantilla docente siempre sin modificar)."
  value       = local.user_data_parts
}

output "portal_template" {
  description = "Plantilla del paquete docente usada en el user data de la Launch Template."
  value       = "user_data_${var.portal_package}.sh.tpl"
}

output "target_group_settings" {
  description = "Health check y afinidad del Target Group."
  value = {
    health_check_path    = aws_lb_target_group.portal.health_check[0].path
    health_check_matcher = aws_lb_target_group.portal.health_check[0].matcher
    deregistration_delay = aws_lb_target_group.portal.deregistration_delay
    stickiness_type      = aws_lb_target_group.portal.stickiness[0].type
    stickiness_enabled   = aws_lb_target_group.portal.stickiness[0].enabled
    stickiness_seconds   = aws_lb_target_group.portal.stickiness[0].cookie_duration
  }
}

output "launch_template_settings" {
  description = "Tipo, perfil, monitoreo e IMDS de la Launch Template."
  value = {
    instance_type        = aws_launch_template.portal.instance_type
    iam_instance_profile = aws_launch_template.portal.iam_instance_profile[0].name
    detailed_monitoring  = aws_launch_template.portal.monitoring[0].enabled
    http_tokens          = aws_launch_template.portal.metadata_options[0].http_tokens
    hop_limit            = aws_launch_template.portal.metadata_options[0].http_put_response_hop_limit
  }
}

output "alb_ingress_cidrs" {
  description = "Orígenes HTTP 80 autorizados en el SG del ALB."
  value       = sort([for r in aws_vpc_security_group_ingress_rule.alb_http : r.cidr_ipv4])
}
