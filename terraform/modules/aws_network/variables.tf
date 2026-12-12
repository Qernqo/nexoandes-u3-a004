variable "name_prefix" {
  description = "Prefijo de nombres na-u3-cNN-aNNN."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR de la VPC (10.X.0.0/16)."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr debe ser un CIDR IPv4 válido."
  }
}

variable "availability_zones" {
  description = "Zonas fijas de las subredes públicas (una subred por zona). Validadas por el docente para m7i-flex.large."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]

  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "Se requieren exactamente dos zonas distintas (requisito del ALB y del diseño U3)."
  }
}

variable "subnet_cidrs" {
  description = "CIDR de cada subred pública, en el mismo orden que availability_zones (10.X.10.0/24 y 10.X.20.0/24)."
  type        = list(string)

  validation {
    condition     = length(var.subnet_cidrs) == 2 && alltrue([for c in var.subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "subnet_cidrs debe contener dos CIDR IPv4 válidos."
  }
}
