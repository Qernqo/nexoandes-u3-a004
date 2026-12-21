# ---------------------------------------------------------------------------
# Identidad y red
# ---------------------------------------------------------------------------

variable "name_prefix" {
  description = "Prefijo de nombres na-u3-cNN-aNNN."
  type        = string
}

variable "student" {
  description = "Identificador del alumno (aNNN)."
  type        = string
}

variable "course" {
  description = "Código de curso (cNN)."
  type        = string
}

variable "x" {
  description = "Número X asignado por el docente (1 a 254)."
  type        = number
}

variable "aws_region" {
  description = "Región del despliegue (se envía al Portal como aws_region)."
  type        = string
}

variable "vpc_id" {
  description = "VPC donde se despliega el Portal."
  type        = string
}

variable "subnet_ids" {
  description = "Subredes públicas en zonas distintas (ALB y ASG)."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Se requieren al menos dos subredes en zonas distintas."
  }
}

variable "operator_cidrs" {
  description = "Orígenes HTTP 80 autorizados hacia el ALB: 1 o 2 IPv4 /32 (operador y, opcional, CloudShell)."
  type        = list(string)

  validation {
    condition = (
      length(var.operator_cidrs) >= 1 && length(var.operator_cidrs) <= 2 &&
      alltrue([for c in var.operator_cidrs : can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}/32$", c)) && can(cidrhost(c, 0)) && c != "0.0.0.0/32"])
    )
    error_message = "operator_cidrs: 1 o 2 direcciones IPv4 con prefijo /32 (nunca 0.0.0.0/0)."
  }
}

# ---------------------------------------------------------------------------
# Cómputo
# ---------------------------------------------------------------------------

variable "ami_id" {
  description = "AMI Ubuntu Server 24.04 LTS x86_64 fijada para la plantilla de cómputo."
  type        = string
}

variable "instance_type" {
  description = "Tipo de instancia (validado por el docente en us-east-1a/1b)."
  type        = string
  default     = "m7i-flex.large"
}

variable "portal_package" {
  description = "Paquete docente del Portal: u3 (U3 0.1.2, partida y retorno) o et (Examen Transversal ET 1.0.0)."
  type        = string
  default     = "u3"

  validation {
    condition     = contains(["u3", "et"], var.portal_package)
    error_message = "portal_package debe ser \"u3\" o \"et\"."
  }
}

variable "asg_release" {
  description = "Sufijo del nombre del ASG: \"\" => <prefijo>-asg; \"et\" => <prefijo>-asg-et. Cambiarlo reemplaza el grupo."
  type        = string
  default     = ""

  validation {
    condition     = can(regex("^[a-z0-9-]{0,20}$", var.asg_release))
    error_message = "asg_release: hasta 20 caracteres en minúsculas, dígitos o '-'."
  }
}

variable "portal_version" {
  description = "Versión funcional del Portal (se envía como app_version)."
  type        = string
  default     = "u3-0.1.2"
}

variable "build_ref" {
  description = "Referencia del commit desplegado (se envía como build)."
  type        = string
}

variable "common_tags" {
  description = "Tags comunes U3 (se aplican a instancias, volúmenes, ENI y ASG)."
  type        = map(string)
}

# ---------------------------------------------------------------------------
# Capacidad
# ---------------------------------------------------------------------------

variable "portal_enabled" {
  description = "false = etapa 1 (min=0, max=0, sin instancias); true = etapa 2 (min_size/max_size)."
  type        = bool
  default     = false
}

variable "min_size" {
  description = "Capacidad mínima del ASG en operación (etapa 2)."
  type        = number
  default     = 2

  validation {
    condition     = var.min_size >= 2 && var.min_size <= var.max_size
    error_message = "min_size debe ser >= 2 (una instancia por zona) y <= max_size."
  }
}

variable "max_size" {
  description = "Capacidad máxima del ASG en operación (etapa 2)."
  type        = number
  default     = 3

  validation {
    condition     = var.max_size + var.replacement_reserve <= 6
    error_message = "max_size + replacement_reserve debe ser <= 6 (límite docente de EC2 por cuenta)."
  }
}

variable "replacement_reserve" {
  description = "Posiciones reservadas para el reemplazo (mantenimiento lanzar-antes-de-terminar)."
  type        = number
  default     = 2

  validation {
    condition     = var.replacement_reserve >= 1 && var.replacement_reserve <= 3 && floor(var.replacement_reserve) == var.replacement_reserve
    error_message = "replacement_reserve debe ser un entero entre 1 y 3."
  }
}

# ---------------------------------------------------------------------------
# Generador del Portal (techos del paquete; valores a autorizar por el docente)
# ---------------------------------------------------------------------------

variable "max_load_seconds" {
  description = "Duración máxima de una activación de carga (5 a 600 s; el techo del paquete u3 es 300 s, precondición)."
  type        = number
  default     = 300

  validation {
    condition     = var.max_load_seconds >= 5 && var.max_load_seconds <= 600 && floor(var.max_load_seconds) == var.max_load_seconds
    error_message = "max_load_seconds debe ser un entero entre 5 y 600."
  }
}

variable "max_cpu_percent" {
  description = "Ocupación nominal máxima por proceso de carga (10 a 90 %; el techo del paquete u3 es 70 %, precondición)."
  type        = number
  default     = 70

  validation {
    condition     = var.max_cpu_percent >= 10 && var.max_cpu_percent <= 90 && floor(var.max_cpu_percent) == var.max_cpu_percent
    error_message = "max_cpu_percent debe ser un entero entre 10 y 90."
  }
}

variable "max_workers" {
  description = "Procesos de carga máximos (1 o 2)."
  type        = number
  default     = 2

  validation {
    condition     = contains([1, 2], var.max_workers)
    error_message = "max_workers debe ser 1 o 2."
  }
}

# ---------------------------------------------------------------------------
# Coordinación y balanceo
# ---------------------------------------------------------------------------

variable "coord_bucket" {
  description = "Bucket S3 privado de coordinación (existente)."
  type        = string
}

variable "coord_prefix" {
  description = "Prefijo de control común a todos los backends."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9/_-]{2,100}$", var.coord_prefix))
    error_message = "coord_prefix: minúsculas, dígitos, '/', '_' o '-' (regla del Portal 0.1.2)."
  }
}

variable "lb_stickiness" {
  description = "Afinidad lb_cookie (300 s) en el Target Group. Requiere autorización docente."
  type        = bool
  default     = true
}
