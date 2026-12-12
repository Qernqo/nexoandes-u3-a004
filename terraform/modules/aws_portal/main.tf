# Módulo aws_portal: entrada de tráfico (ALB + Target Group /health) y cómputo
# (Launch Template + Auto Scaling Group con nombre estable y salud ELB).
#
# Controladores U3 (no Terraform):
#   - Demanda: política target tracking (módulo aws_monitoring) ajusta la capacidad deseada.
#   - Falla:   el ASG, con salud ELB, reemplaza la instancia que el Target Group marca unhealthy.
# Terraform administra mínimo, máximo, plantilla, salud, métricas y mantenimiento.

data "aws_caller_identity" "current" {}

locals {
  # Nombre ESTABLE del ASG: es entrada del user data. Se calcula aquí (no se lee del
  # recurso) para no crear el ciclo Launch Template -> ASG -> Launch Template.
  asg_name = "${var.name_prefix}-asg"

  # Etapa 1 (portal_enabled = false): grupo sin instancias hasta cargar el token.
  # Etapa 2 (portal_enabled = true): capacidad de operación.
  effective_min_size = var.portal_enabled ? var.min_size : 0
  effective_max_size = var.portal_enabled ? var.max_size : 0

  # Configuración del Portal U3 0.1.2: TODAS las claves del README docente, sin secretos.
  # account_id se obtiene de la identidad del llamador: nunca se escribe literal.
  portal_u3_config = {
    student             = var.student
    course              = var.course
    x                   = var.x
    build               = var.build_ref
    app_version         = var.portal_version
    account_id          = data.aws_caller_identity.current.account_id
    aws_region          = var.aws_region
    asg_name            = local.asg_name
    target_group_arn    = aws_lb_target_group.portal.arn
    coord_bucket        = var.coord_bucket
    coord_prefix        = var.coord_prefix
    instance_limit      = 6
    replacement_reserve = var.replacement_reserve
    max_load_seconds    = var.max_load_seconds
    max_cpu_percent     = var.max_cpu_percent
    max_workers         = var.max_workers
  }

  # Artefacto docente sin modificar. La plantilla supera 16 KiB: base64gzip es obligatorio
  # (no envolver en otro base64encode). path.root = directorio terraform/.
  user_data_b64 = base64gzip(templatefile("${path.root}/templates/user_data_u3.sh.tpl", {
    portal_config_b64 = base64encode(jsonencode(local.portal_u3_config))
  }))

  instance_tags = merge(var.common_tags, {
    Name           = "${var.name_prefix}-ec2"
    portal_version = var.portal_version
    build_ref      = var.build_ref
  })
}

# ---------------------------------------------------------------------------
# Security Groups
# ---------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-sg-alb"
  description = "ALB del Portal: HTTP 80 solo desde las IP /32 autorizadas"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-alb"
  }
}

resource "aws_security_group" "ec2" {
  name        = "${var.name_prefix}-sg-ec2"
  description = "EC2 del Portal: HTTP 80 solo desde el SG del ALB; sin SSH"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-ec2"
  }
}

# El token del operador viaja por HTTP (sin certificado autorizado): solo IP /32 conocidas.
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  for_each = toset(var.operator_cidrs)

  security_group_id = aws_security_group.alb.id
  description       = "HTTP 80 desde origen autorizado del operador"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ec2" {
  security_group_id            = aws_security_group.alb.id
  description                  = "ALB hacia destinos (puerto de aplicacion y health check)"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.ec2.id
}

resource "aws_vpc_security_group_ingress_rule" "ec2_from_alb" {
  #checkov:skip=CKV_AWS_260:Falso positivo: el origen es el SG del ALB (referenced_security_group_id), no 0.0.0.0/0
  security_group_id            = aws_security_group.ec2.id
  description                  = "HTTP 80 unicamente desde el SG del ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
}

# Salida sin NAT (IP pública + IGW): apt (80/443), PyPI (443) y APIs AWS (443).
resource "aws_vpc_security_group_egress_rule" "ec2_out" {
  for_each = toset(["80", "443"])

  security_group_id = aws_security_group.ec2.id
  description       = "Salida ${each.value}/tcp para bootstrap y APIs AWS"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  cidr_ipv4         = "0.0.0.0/0"
}

# ---------------------------------------------------------------------------
# Entrada de tráfico: ALB internet-facing, Target Group y listener HTTP 80
# ---------------------------------------------------------------------------

resource "aws_lb" "portal" {
  name                       = "${var.name_prefix}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.subnet_ids
  drop_invalid_header_fields = true

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

resource "aws_lb_target_group" "portal" {
  name                 = "${var.name_prefix}-tg"
  port                 = 80
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  # /health: 200 normal, 503 con la falla inyectada. 2 fallos x 10 s => unhealthy en ~20-30 s.
  health_check {
    enabled             = true
    path                = "/health"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  # Afinidad por cookie del ALB: facilita que la consulta y el POST del Portal lleguen a la
  # misma instancia (el Portal rechaza el POST si llega a otra). Requiere autorización docente.
  # El observador (curl sin cookies) sigue midiendo el reparto real.
  stickiness {
    type            = "lb_cookie"
    cookie_duration = 300
    enabled         = var.lb_stickiness
  }

  tags = {
    Name = "${var.name_prefix}-tg"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.portal.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.portal.arn
  }

  tags = {
    Name = "${var.name_prefix}-listener-http"
  }
}

# ---------------------------------------------------------------------------
# Plantilla de cómputo (AMI fijada + Portal U3 0.1.2 + perfil del laboratorio)
# ---------------------------------------------------------------------------

resource "aws_launch_template" "portal" {
  name                   = "${var.name_prefix}-lt"
  description            = "Portal NexoAndes U3 ${var.portal_version} build ${var.build_ref}"
  image_id               = var.ami_id
  instance_type          = var.instance_type
  update_default_version = true
  user_data              = local.user_data_b64

  # Perfil existente del Learner Lab (no se crea ni modifica IAM).
  iam_instance_profile {
    name = "LabInstanceProfile"
  }

  # Monitoreo detallado (1 min): la política evalúa la CPU cada 60 s. Sin él (5 min),
  # una carga de 300 s no alcanzaría a evaluarse. m7i-flex no usa créditos de CPU,
  # por eso no hay credit_specification.
  monitoring {
    enabled = true
  }

  network_interfaces {
    associate_public_ip_address = true
    delete_on_termination       = true
    security_groups             = [aws_security_group.ec2.id]
  }

  # IMDSv2 obligatorio (el Portal usa exclusivamente IMDSv2).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  tag_specifications {
    resource_type = "instance"
    tags          = local.instance_tags
  }

  tag_specifications {
    resource_type = "volume"
    tags          = local.instance_tags
  }

  tag_specifications {
    resource_type = "network-interface"
    tags          = local.instance_tags
  }

  tags = {
    Name           = "${var.name_prefix}-lt"
    portal_version = var.portal_version
    build_ref      = var.build_ref
  }

  lifecycle {
    # Límite EC2: 16 KiB de user data antes de base64 => 21848 caracteres en base64.
    precondition {
      condition     = length(local.user_data_b64) <= 21848
      error_message = "El user data comprimido supera 16 KiB (21848 caracteres en base64)."
    }
  }
}

# ---------------------------------------------------------------------------
# Auto Scaling Group: nombre estable, salud ELB y capacidad administrada por política
# ---------------------------------------------------------------------------

resource "aws_autoscaling_group" "portal" {
  # Nombre estable (sin versión de plantilla, sin create_before_destroy): el grupo es
  # el mismo durante toda la unidad; la política y la salud ELB operan sobre él.
  name                = local.asg_name
  min_size            = local.effective_min_size
  max_size            = local.effective_max_size
  vpc_zone_identifier = var.subnet_ids
  target_group_arns   = [aws_lb_target_group.portal.arn]

  # desired_capacity NO se declara: la administra la política target tracking.
  # Si Terraform la fijara, el siguiente apply desharía el escalamiento automático.
  # Al pasar min_size de 0 a 2 (etapa 2), AWS sube la capacidad deseada al mínimo.

  health_check_type         = "ELB"
  health_check_grace_period = 300
  default_instance_warmup   = 180

  wait_for_capacity_timeout = "15m"
  min_elb_capacity          = 0

  # Métricas del grupo cada minuto (panel y verificación de capacidad).
  metrics_granularity = "1Minute"
  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
    "GroupMinSize",
    "GroupMaxSize",
  ]

  # Reemplazos "lanzar antes de terminar" (hasta 150 %), cubiertos por replacement_reserve.
  instance_maintenance_policy {
    min_healthy_percentage = 100
    max_healthy_percentage = 150
  }

  # Sin instance_refresh: la SCP del Learner Lab deniega autoscaling:StartInstanceRefresh.
  # Una versión nueva de la plantilla solo llega a instancias lanzadas o reemplazadas después.
  launch_template {
    id      = aws_launch_template.portal.id
    version = aws_launch_template.portal.latest_version
  }

  dynamic "tag" {
    for_each = merge(var.common_tags, { Name = local.asg_name })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = false # las instancias se etiquetan desde la Launch Template
    }
  }
}
