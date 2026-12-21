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
# Consultada el 2026-12-12: ubuntu-noble-24.04-amd64-server-20261211 (creada 2026-12-11).
# Fijada (sin most_recent) para evitar reemplazos no intencionados de la plantilla.
ami_id = "ami-0a084a1652a5603a3"

# --- Portal: versión et del Examen Transversal (paquete docente ET 1.0.0) ---
# Partida/retorno: portal_package = "u3", portal_version = "u3-0.1.2", asg_release = "" (tag et-partida).
# Cambio: asg_release = "et" renombra el ASG (na-u3-c50-a004-asg-et) y fuerza el reemplazo de ASG
# (create_before_destroy + min_elb_capacity 2): mismo ALB y Target Group.
portal_package = "et"
portal_version = "et"
asg_release    = "et"
lb_stickiness  = true

# --- Capacidad ---
# Etapa 1 (preparación): false => ASG min = max = 0, sin instancias hasta cargar el token.
# Etapa 2 (operación):   true  => min_size / max_size (cambio por PR, Fase F).
portal_enabled      = true
min_size            = 2
max_size            = 3
replacement_reserve = 2 # 3 + 2 = 5 <= 6

# --- Política de demanda (target tracking, CPU promedio del grupo) ---
cpu_target = 40

# --- Generador (techos del paquete, a autorizar por el docente) ---
max_load_seconds = 600
max_cpu_percent  = 90
max_workers      = 2
