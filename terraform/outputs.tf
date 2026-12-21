# Salidas: correlacionan código, recursos, endpoint y coordinación. Sin ID de cuenta.

output "context" {
  description = "Contexto e identidad U3 desplegados."
  value = {
    proveedor      = "aws"
    region         = var.aws_region
    name_prefix    = local.name_prefix
    alumno         = local.student
    curso          = var.course
    x              = var.x
    portal_package = var.portal_package
    portal_version = var.portal_version
    build_ref      = var.build_ref
    portal_enabled = var.portal_enabled
  }
}

output "network" {
  description = "VPC y subredes reales (CIDR y zona)."
  value = {
    vpc_id   = module.network.vpc_id
    vpc_cidr = module.network.vpc_cidr
    subnets  = module.network.subnets
  }
}

output "portal_endpoint" {
  description = "Endpoint de servicio: DNS del ALB (acceso restringido a operator_cidrs)."
  value       = "http://${module.portal.alb_dns_name}"
}

output "compute" {
  description = "Paquete y versión del Portal, ASG, plantilla, Target Group y capacidad efectiva."
  value = {
    portal_package          = var.portal_package
    portal_version          = var.portal_version
    asg_release             = var.asg_release
    asg_name                = module.portal.asg_name
    launch_template_id      = module.portal.launch_template_id
    launch_template_version = module.portal.launch_template_version
    target_group_arn        = module.portal.target_group_arn
    instance_type           = var.instance_type
    min_size                = module.portal.min_size
    max_size                = module.portal.max_size
    replacement_reserve     = var.replacement_reserve
  }
}

output "coordination" {
  description = "Bucket y prefijo de coordinación del Portal (plan B: gestionado por el pipeline)."
  value = {
    bucket      = var.coord_bucket_name
    prefix      = local.coord_prefix
    gestionador = "pipeline (scripts/coord_bucket.sh)"
  }
}

output "user_data_b64_bytes" {
  description = "Tamaño del user data base64gzip (límite EC2: 21848 caracteres = 16 KiB)."
  value       = module.portal.user_data_b64_bytes
}

output "monitoring" {
  description = "Política de demanda, alarmas informativas y panel CloudWatch."
  value = {
    policy_name    = module.monitoring.policy_name
    cpu_target     = var.cpu_target
    alarm_names    = module.monitoring.alarm_names
    dashboard_name = module.monitoring.dashboard_name
    dashboard_url  = module.monitoring.dashboard_url
  }
}
