# Parámetros NO secretos del despliegue U3 (se versionan).
# build_ref NO va aquí: lo calcula el pipeline a partir del commit.
# operator_cidrs NO va aquí: lo entrega el pipeline (-var) o un *.auto.tfvars ignorado.

# --- Identidad ---
x      = 4
course = "c50"

# --- AWS ---
aws_region         = "us-east-1"
availability_zones = ["us-east-1a", "us-east-1b"]
instance_type      = "m7i-flex.large"

# AMI Ubuntu Server 24.04 LTS x86_64 de Canonical (owner 099720109477).
# PENDIENTE: completar con la AMI consultada en la sesión del Learner Lab
# (comando de la Fase 3 de la guía). El valor de abajo NO es válido a propósito:
# la validación de ami_id detiene el plan hasta reemplazarlo.
ami_id = "ami-COMPLETAR"

# --- Portal U3 0.1.2 ---
portal_version = "u3-0.1.2"
lb_stickiness  = true

# --- Capacidad ---
# Etapa 1 (preparación): false => ASG min = max = 0, sin instancias hasta cargar el token.
# Etapa 2 (operación):   true  => min_size / max_size (cambio por PR, Fase F).
portal_enabled      = false
min_size            = 2
max_size            = 3
replacement_reserve = 2 # 3 + 2 = 5 <= 6

# --- Política de demanda (target tracking, CPU promedio del grupo) ---
cpu_target = 25

# --- Generador (techos del paquete, a autorizar por el docente) ---
max_load_seconds = 300
max_cpu_percent  = 70
max_workers      = 2
