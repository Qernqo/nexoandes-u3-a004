# Orquestación (root) del Portal Operacional NexoAndes U3 en AWS (Examen Transversal: versión et).
# Módulos propios: red (aws_network), coordinación S3 (aws_coordination),
# entrada/cómputo (aws_portal) y monitoreo/política (aws_monitoring). Azure: restricción heredada de U2 (no implementado);
# U3 no lo afecta y no se crea código Azure.

# Solo para comprobar que las zonas fijadas siguen disponibles en la cuenta.
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }

  # Resultado acotado a las zonas fijadas (no crece si AWS agrega zonas).
  filter {
    name   = "zone-name"
    values = var.availability_zones
  }
}

locals {
  # Identidad U3 (convención del curso)
  student     = format("a%03d", var.x)
  name_prefix = "na-u3-${var.course}-${local.student}"

  common_tags = {
    proyecto       = "NexoAndes"
    fase           = "U3"
    alumno         = local.student
    curso          = var.course
    proveedor      = "aws"
    gestionado_por = "terraform"
  }

  # Direccionamiento: VPC 10.X.0.0/16, subred A 10.X.10.0/24, subred B 10.X.20.0/24
  vpc_cidr     = "10.${var.x}.0.0/16"
  subnet_cidrs = ["10.${var.x}.10.0/24", "10.${var.x}.20.0/24"]

  # Prefijo de control común a todos los backends del Portal.
  coord_prefix = coalesce(var.coord_prefix, "${local.name_prefix}/control")
}

# Aviso (no bloquea el plan) si una zona fijada no figura como disponible.
check "zonas_disponibles" {
  assert {
    condition     = alltrue([for az in var.availability_zones : contains(data.aws_availability_zones.available.names, az)])
    error_message = "Alguna zona de availability_zones no está disponible en la cuenta/región."
  }
}

module "network" {
  source = "./modules/aws_network"

  name_prefix        = local.name_prefix
  vpc_cidr           = local.vpc_cidr
  subnet_cidrs       = local.subnet_cidrs
  availability_zones = var.availability_zones
}

# ---------------------------------------------------------------------------
# Bucket de coordinación: PLAN B (pipeline con AWS CLI)
# ---------------------------------------------------------------------------
# El apply de la etapa 1 (run 49014604628) falló con AccessDenied: la SCP del Learner Lab
# deniega s3:GetBucketObjectLockConfiguration, lectura que el provider necesita para
# administrar aws_s3_bucket. El bucket SÍ se creó (quedó tainted en el state).
#
# Los bloques removed con destroy = false hacen que Terraform OLVIDE esos recursos (los quita
# del state) SIN destruirlos en AWS: el bucket se conserva y pasa a administrarlo el pipeline
# con scripts/coord_bucket.sh (ensure/destroy). Su nombre llega como var.coord_bucket_name
# (variable de repositorio COORD_BUCKET). El módulo aws_coordination queda como plan A documentado.
removed {
  from = module.coordination.aws_s3_bucket.coord

  lifecycle {
    destroy = false
  }
}

removed {
  from = module.coordination.random_id.suffix

  lifecycle {
    destroy = false
  }
}

module "portal" {
  source = "./modules/aws_portal"

  name_prefix    = local.name_prefix
  student        = local.student
  course         = var.course
  x              = var.x
  aws_region     = var.aws_region
  vpc_id         = module.network.vpc_id
  subnet_ids     = values(module.network.subnet_ids)
  operator_cidrs = var.operator_cidrs
  common_tags    = local.common_tags

  ami_id         = var.ami_id
  instance_type  = var.instance_type
  portal_package = var.portal_package
  portal_version = var.portal_version
  asg_release    = var.asg_release
  build_ref      = var.build_ref

  portal_enabled      = var.portal_enabled
  min_size            = var.min_size
  max_size            = var.max_size
  replacement_reserve = var.replacement_reserve

  max_load_seconds = var.max_load_seconds
  max_cpu_percent  = var.max_cpu_percent
  max_workers      = var.max_workers

  coord_bucket  = var.coord_bucket_name
  coord_prefix  = local.coord_prefix
  lb_stickiness = var.lb_stickiness
}

module "monitoring" {
  source = "./modules/aws_monitoring"

  name_prefix             = local.name_prefix
  aws_region              = var.aws_region
  asg_name                = module.portal.asg_name
  alb_arn_suffix          = module.portal.alb_arn_suffix
  target_group_arn_suffix = module.portal.target_group_arn_suffix
  cpu_target              = var.cpu_target
  portal_package          = var.portal_package
  portal_version          = var.portal_version
}
