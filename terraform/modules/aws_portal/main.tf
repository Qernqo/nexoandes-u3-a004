# Módulo aws_portal: entrada de tráfico (ALB + Target Group /health) y cómputo
# (Launch Template + Auto Scaling Group con salud ELB). El paquete del Portal (u3 | et) se elige
# por variable; el nombre del ASG cambia con asg_release para el reemplazo de ASG del examen.
#
# Controladores U3 (no Terraform):
#   - Demanda: política target tracking (módulo aws_monitoring) ajusta la capacidad deseada.
#   - Falla:   el ASG, con salud ELB, reemplaza la instancia que el Target Group marca unhealthy.
# Terraform administra mínimo, máximo, plantilla, salud, métricas y mantenimiento.

data "aws_caller_identity" "current" {}

locals {
  # Nombre del ASG por versión: <prefijo>-asg (base) o <prefijo>-asg-<release> (cambio et).
  # Es ENTRADA ESTABLE del user data: se calcula aquí (no se lee del recurso) para no crear el
  # ciclo Launch Template -> ASG -> Launch Template.
  asg_name = var.asg_release == "" ? "${var.name_prefix}-asg" : "${var.name_prefix}-asg-${var.asg_release}"

  # Techos del generador según el paquete docente (README U3 0.1.2 y README ET 1.0.0).
  package_limits = {
    u3 = { max_load_seconds = 300, max_cpu_percent = 70 }
    et = { max_load_seconds = 600, max_cpu_percent = 90 }
  }

  # Etapa 1 (portal_enabled = false): grupo sin instancias hasta cargar el token.
  # Etapa 2 (portal_enabled = true): capacidad de operación.
  effective_min_size = var.portal_enabled ? var.min_size : 0
  effective_max_size = var.portal_enabled ? var.max_size : 0

  # Configuración del Portal: mismas claves para u3 0.1.2 y et 1.0.0, sin secretos. Mismo bucket,
  # prefijo y token para ambos paquetes: deben coexistir durante el reemplazo de ASG.
  # account_id se obtiene de la identidad del llamador: nunca se escribe literal.
  portal_config = {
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

  # Artefacto docente sin modificar. path.root = directorio terraform/.
  portal_script = templatefile("${path.root}/templates/user_data_${var.portal_package}.sh.tpl", {
    portal_config_b64 = base64encode(jsonencode(local.portal_config))
  })

  # ADAPTACIÓN DEL EXAMEN (restricción del paquete ET 1.0.0, 2026-12-21).
  # 1) Run 50711460265: el bootstrap ET crea /opt/nexoandes/venv como root:root 0750 (umask 027) y, a
  #    diferencia de U3 0.1.2, no da acceso al grupo nexoandes: el servicio falla con status=203/EXEC.
  # 2) Run 50715311863: el primer arreglo (multipart MIME) falló porque cloud-init 26.2 vuelve a codificar
  #    las partes MIME sin base64 con raw-unicode-escape y corrompe los caracteres no ASCII de la plantilla
  #    (UnicodeEncodeError, surrogates). El user data plano no tiene ese problema.
  # Solución: user data plano con un ENVOLTORIO solo ASCII que (a) escribe un drop-in de systemd con
  # ExecStartPre=+ (las mismas dos líneas de U3 0.1.2) y (b) decodifica la plantilla docente renderizada,
  # guardada como base64(gzip), y la ejecuta con exec. La plantilla llega byte a byte sin modificar.
  # Solo para el paquete et; u3 se entrega como siempre.
  et_wrapper = <<-EOT
    #!/bin/bash
    # NexoAndes - envoltorio del examen para el paquete ET 1.0.0 (plantilla docente sin modificar).
    set -euo pipefail
    install -d -m 0755 /etc/systemd/system/nexoandes-et.service.d
    cat > /etc/systemd/system/nexoandes-et.service.d/10-permisos-venv.conf <<'DROPIN'
    # Adaptacion del examen: permisos del venv (equivalente a U3 0.1.2).
    [Service]
    ExecStartPre=+/bin/sh -c 'chgrp -R nexoandes /opt/nexoandes/venv && chmod -R g+rX /opt/nexoandes/venv'
    DROPIN
    install -d -m 0700 /var/lib/nexoandes-bootstrap
    base64 -d > /var/lib/nexoandes-bootstrap/user_data_et.sh.gz <<'PAQUETE'
    ${base64gzip(local.portal_script)}
    PAQUETE
    gunzip -f /var/lib/nexoandes-bootstrap/user_data_et.sh.gz
    chmod 0700 /var/lib/nexoandes-bootstrap/user_data_et.sh
    exec /var/lib/nexoandes-bootstrap/user_data_et.sh
  EOT

  user_data_parts = var.portal_package == "et" ? [
    "envoltorio: drop-in de permisos del venv",
    "plantilla: user_data_et.sh.tpl (sin modificar, base64+gzip, exec)",
  ] : ["plantilla: user_data_${var.portal_package}.sh.tpl (sin modificar)"]

  user_data_raw = var.portal_package == "et" ? local.et_wrapper : local.portal_script

  # La plantilla supera 16 KiB: base64gzip es obligatorio (no envolver en otro base64encode).
  user_data_b64 = base64gzip(local.user_data_raw)

  instance_tags = merge(var.common_tags, {
    Name           = "${var.name_prefix}-ec2"
    portal_package = var.portal_package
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
# Plantilla de cómputo (AMI fijada + paquete del Portal u3 | et + perfil del laboratorio)
# ---------------------------------------------------------------------------

resource "aws_launch_template" "portal" {
  name                   = "${var.name_prefix}-lt"
  description            = "Portal NexoAndes paquete ${var.portal_package} version ${var.portal_version} build ${var.build_ref}"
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
    portal_package = var.portal_package
    portal_version = var.portal_version
    build_ref      = var.build_ref
  }

  lifecycle {
    # Límite EC2: 16 KiB de user data antes de base64 => 21848 caracteres en base64.
    precondition {
      condition     = length(local.user_data_b64) <= 21848
      error_message = "El user data comprimido supera 16 KiB (21848 caracteres en base64)."
    }

    # Techos del generador acotados al paquete (u3: 5-300 s y 10-70 %; et: 5-600 s y 10-90 %).
    precondition {
      condition = (
        var.max_load_seconds <= local.package_limits[var.portal_package].max_load_seconds &&
        var.max_cpu_percent <= local.package_limits[var.portal_package].max_cpu_percent
      )
      error_message = "max_load_seconds o max_cpu_percent superan los techos del paquete seleccionado (u3: 300 s y 70 %; et: 600 s y 90 %)."
    }
  }
}

# ---------------------------------------------------------------------------
# Auto Scaling Group: reemplazo de ASG, salud ELB y capacidad administrada por política
# ---------------------------------------------------------------------------
#
# Estrategia de actualización heredada de U2 (reemplazo de ASG): la SCP del Learner Lab deniega
# autoscaling:StartInstanceRefresh, y una versión nueva de la Launch Template solo llega a instancias
# lanzadas después. Cambiar asg_release cambia el nombre del grupo y fuerza su reemplazo; con
# create_before_destroy Terraform CREA primero el grupo nuevo en el MISMO Target Group (endpoint
# estable), espera min_elb_capacity destinos healthy de ese grupo y recién entonces destruye el grupo
# anterior (drenaje de 30 s del Target Group). Si el grupo nuevo no llega a healthy en
# wait_for_capacity_timeout, el apply falla y el anterior sigue atendiendo. Controlador único: el pipeline.

resource "aws_autoscaling_group" "portal" {
  # Nombre por versión (local.asg_name): <prefijo>-asg o <prefijo>-asg-<asg_release>.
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

  # Continuidad: con el Portal habilitado, el grupo nuevo debe tener min_size destinos healthy en el
  # Target Group antes de que Terraform retire el anterior. En la etapa 1 (sin instancias) no se espera.
  wait_for_capacity_timeout = "15m"
  min_elb_capacity          = var.portal_enabled ? var.min_size : 0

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

  lifecycle {
    create_before_destroy = true
  }
}
