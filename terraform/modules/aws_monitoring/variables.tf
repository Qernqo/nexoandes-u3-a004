variable "name_prefix" {
  description = "Prefijo de nombres na-u3-cNN-aNNN."
  type        = string
}

variable "aws_region" {
  description = "Región de las métricas del panel."
  type        = string
}

variable "asg_name" {
  description = "Nombre del ASG sobre el que actúa la política."
  type        = string
}

variable "alb_arn_suffix" {
  description = "Dimensión LoadBalancer (arn_suffix del ALB)."
  type        = string
}

variable "target_group_arn_suffix" {
  description = "Dimensión TargetGroup (arn_suffix del Target Group)."
  type        = string
}

variable "cpu_target" {
  description = "Objetivo de CPU promedio del grupo (%) de la política target tracking."
  type        = number
  default     = 25

  validation {
    condition     = var.cpu_target >= 10 && var.cpu_target <= 90
    error_message = "cpu_target debe estar entre 10 y 90 %."
  }
}
