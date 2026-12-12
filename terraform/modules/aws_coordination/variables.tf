variable "name_prefix" {
  description = "Prefijo de nombres na-u3-cNN-aNNN (también es la raíz del prefijo de control)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{2,40}$", var.name_prefix))
    error_message = "name_prefix: minúsculas, dígitos y guiones (nombre de bucket S3 válido)."
  }
}
