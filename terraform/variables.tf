# ---------------------------------------------------------------------------
# Identidad U3 (convención del curso)
# ---------------------------------------------------------------------------

variable "x" {
  description = "Número asignado por el docente (1 a 254). Define alumno aNNN y el direccionamiento."
  type        = number

  validation {
    condition     = var.x >= 1 && var.x <= 254 && floor(var.x) == var.x
    error_message = "x debe ser un entero entre 1 y 254."
  }
}

variable "course" {
  description = "Código de curso con formato cNN (ej.: c01)."
  type        = string

  validation {
    condition     = can(regex("^c[0-9]{2}$", var.course))
    error_message = "course debe tener el formato cNN (ej.: c01)."
  }
}

variable "build_ref" {
  description = "Referencia real del código desplegado (commit corto). La entrega el pipeline."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]{4,80}$", var.build_ref))
    error_message = "build_ref: 4 a 80 caracteres (letras, números, punto, guion o guion bajo)."
  }
}

# ---------------------------------------------------------------------------
# Contexto AWS y red
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "Región AWS autorizada (Learner Lab: us-east-1)."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "aws_region debe ser us-east-1 o us-west-2 (regiones del Portal U3)."
  }
}

variable "availability_zones" {
  description = "Zonas fijas de las dos subredes públicas (validadas por el docente para m7i-flex.large)."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "operator_cidrs" {
  description = <<-EOT
    Orígenes HTTP 80 autorizados hacia el ALB: 1 o 2 IPv4 /32 (operador y, opcional, CloudShell).
    No va en terraform.tfvars: la entrega el pipeline (-var) o un *.auto.tfvars ignorado por Git.
  EOT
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
# Cómputo y Portal
# ---------------------------------------------------------------------------

variable "ami_id" {
  description = "AMI Ubuntu Server 24.04 LTS x86_64 de Canonical fijada (sin most_recent, para evitar reemplazos no intencionados)."
  type        = string

  validation {
    condition     = can(regex("^ami-[0-9a-f]{8,17}$", var.ami_id))
    error_message = "ami_id debe tener el formato ami-xxxxxxxx (completar con la AMI consultada en la sesión)."
  }
}

variable "instance_type" {
  description = "Tipo de instancia validado por el docente en us-east-1a/1b (2 vCPU, sin créditos)."
  type        = string
  default     = "m7i-flex.large"
}

variable "portal_package" {
  description = "Paquete docente del Portal: u3 (U3 0.1.2, partida y retorno) o et (Examen Transversal, ET 1.0.0). Selecciona templates/user_data_<paquete>.sh.tpl."
  type        = string
  default     = "u3"

  validation {
    condition     = contains(["u3", "et"], var.portal_package)
    error_message = "portal_package debe ser \"u3\" o \"et\"."
  }
}

variable "asg_release" {
  description = "Sufijo del nombre del ASG: \"\" => <prefijo>-asg (base); \"et\" => <prefijo>-asg-et. Cambiarlo reemplaza el grupo (create_before_destroy)."
  type        = string
  default     = ""

  validation {
    condition     = can(regex("^[a-z0-9-]{0,20}$", var.asg_release))
    error_message = "asg_release: hasta 20 caracteres en minúsculas, dígitos o '-' (\"\" para el nombre base)."
  }
}

variable "portal_version" {
  description = "Versión funcional del Portal; se envía como app_version (u3-0.1.2 | et)."
  type        = string
  default     = "u3-0.1.2"

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]{1,40}$", var.portal_version))
    error_message = "portal_version: 1 a 40 caracteres (letras, números, punto, guion o guion bajo)."
  }
}

variable "lb_stickiness" {
  description = "Afinidad lb_cookie (300 s) del Target Group. Requiere autorización docente."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Capacidad (etapa 1: portal_enabled = false => min = max = 0)
# ---------------------------------------------------------------------------

variable "portal_enabled" {
  description = "false = etapa 1 (sin instancias hasta cargar el token); true = etapa 2 (min_size/max_size)."
  type        = bool
  default     = false
}

variable "min_size" {
  description = "Capacidad mínima en operación (una instancia por zona)."
  type        = number
  default     = 2

  validation {
    condition     = var.min_size >= 2 && var.min_size <= var.max_size && floor(var.min_size) == var.min_size
    error_message = "min_size debe ser un entero >= 2 y <= max_size."
  }
}

variable "max_size" {
  description = "Capacidad máxima en operación."
  type        = number
  default     = 3

  validation {
    condition     = var.max_size + var.replacement_reserve <= 6 && floor(var.max_size) == var.max_size
    error_message = "max_size + replacement_reserve debe ser <= 6 (límite docente de EC2 por cuenta)."
  }
}

variable "replacement_reserve" {
  description = "Posiciones reservadas para reemplazos lanzar-antes-de-terminar (1 a 3)."
  type        = number
  default     = 2

  validation {
    condition     = var.replacement_reserve >= 1 && var.replacement_reserve <= 3 && floor(var.replacement_reserve) == var.replacement_reserve
    error_message = "replacement_reserve debe ser un entero entre 1 y 3."
  }
}

# ---------------------------------------------------------------------------
# Coordinación del Portal (plan B: bucket gestionado por el pipeline)
# ---------------------------------------------------------------------------

variable "coord_bucket_name" {
  description = "Bucket S3 de coordinación creado por el pipeline (variable de repositorio COORD_BUCKET)."
  type        = string

  validation {
    condition     = can(regex("^na-u3-c[0-9]{2}-a[0-9]{3}-coord-[a-z0-9]+$", var.coord_bucket_name))
    error_message = "coord_bucket_name debe tener la forma na-u3-cNN-aNNN-coord-<sufijo>."
  }
}

variable "coord_prefix" {
  description = "Prefijo de control del Portal. Si es null se usa <name_prefix>/control."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------
# Política de demanda
# ---------------------------------------------------------------------------

variable "cpu_target" {
  description = "Objetivo (%) de CPU promedio del grupo para la política target tracking."
  type        = number
  default     = 25

  validation {
    condition     = var.cpu_target >= 10 && var.cpu_target <= 90
    error_message = "cpu_target debe estar entre 10 y 90 %."
  }
}

# ---------------------------------------------------------------------------
# Generador del Portal (techos del paquete; a autorizar por el docente)
# ---------------------------------------------------------------------------

variable "max_load_seconds" {
  description = "Duración máxima de una activación de carga: techo del paquete (u3: 5-300 s; et: 5-600 s)."
  type        = number
  default     = 300

  validation {
    condition = (
      var.max_load_seconds >= 5 && floor(var.max_load_seconds) == var.max_load_seconds &&
      var.max_load_seconds <= (var.portal_package == "et" ? 600 : 300)
    )
    error_message = "max_load_seconds debe ser un entero entre 5 y 300 (paquete u3) o entre 5 y 600 (paquete et)."
  }
}

variable "max_cpu_percent" {
  description = "Ocupación nominal máxima por proceso: techo del paquete (u3: 10-70 %; et: 10-90 %)."
  type        = number
  default     = 70

  validation {
    condition = (
      var.max_cpu_percent >= 10 && floor(var.max_cpu_percent) == var.max_cpu_percent &&
      var.max_cpu_percent <= (var.portal_package == "et" ? 90 : 70)
    )
    error_message = "max_cpu_percent debe ser un entero entre 10 y 70 (paquete u3) o entre 10 y 90 (paquete et)."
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
