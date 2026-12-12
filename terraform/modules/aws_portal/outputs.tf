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
