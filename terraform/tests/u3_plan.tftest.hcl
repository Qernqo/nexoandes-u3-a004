# Pruebas IaC del despliegue U3 (terraform test, sin AWS real). Desde el Examen Transversal,
# terraform.tfvars declara la versión et: estas pruebas fijan explícitamente la configuración de
# partida/retorno U3 (paquete u3, nombre base del ASG, objetivo 25 % y techos 300 s / 70 %).
# mock_provider simula AWS y random; override_data fija la identidad y las zonas.
# Todas las ejecuciones usan command = plan: no se crea ningún recurso.
#
# Ejecutar desde terraform/:  terraform init -backend=false && terraform test

mock_provider "aws" {
  override_data {
    target = module.portal.data.aws_caller_identity.current
    values = {
      account_id = "123456789012" # cuenta ficticia de documentación
    }
  }

  override_data {
    target = data.aws_availability_zones.available
    values = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }
}

mock_provider "random" {}

# Valores que en el pipeline llegan por -var (build_ref, operator_cidrs) y una AMI
# de formato válido (la real se consulta en la sesión del Learner Lab).
variables {
  ami_id            = "ami-0123456789abcdef0"
  build_ref         = "abc1234"
  operator_cidrs    = ["203.0.113.10/32"]
  coord_bucket_name = "na-u3-c50-a004-coord-abc123" # plan B: lo entrega el pipeline

  # Configuración de partida y de retorno (tag et-partida)
  portal_package   = "u3"
  portal_version   = "u3-0.1.2"
  asg_release      = ""
  cpu_target       = 25
  max_load_seconds = 300
  max_cpu_percent  = 70
}

run "u3_nombre_base_y_plantilla_u3" {
  command = plan

  assert {
    condition     = module.portal.asg_name == "na-u3-c50-a004-asg"
    error_message = "Con asg_release = \"\" el ASG debe conservar el nombre base na-u3-c50-a004-asg."
  }

  assert {
    condition     = module.portal.portal_template == "user_data_u3.sh.tpl"
    error_message = "Con portal_package = \"u3\" debe usarse la plantilla user_data_u3.sh.tpl."
  }

  assert {
    condition     = length(module.portal.user_data_parts) == 1
    error_message = "El paquete u3 se entrega sin adaptación (una sola parte)."
  }
}

run "salud_elb_y_health_check" {
  command = plan

  assert {
    condition     = module.portal.asg_settings.health_check_type == "ELB"
    error_message = "El ASG debe usar salud ELB."
  }

  assert {
    condition     = module.portal.asg_settings.health_check_grace_period == 300
    error_message = "La gracia de salud del ASG debe ser 300 s."
  }

  assert {
    condition     = module.portal.asg_settings.default_instance_warmup == 180
    error_message = "El calentamiento por defecto debe ser 180 s."
  }

  assert {
    condition     = module.portal.target_group_settings.health_check_path == "/health" && module.portal.target_group_settings.health_check_matcher == "200"
    error_message = "El Target Group debe comprobar GET /health con matcher 200."
  }

  assert {
    condition     = module.portal.asg_settings.min_healthy_percentage == 100 && module.portal.asg_settings.max_healthy_percentage == 150
    error_message = "El mantenimiento debe ser lanzar antes de terminar (100/150)."
  }
}

run "politica_target_tracking_cpu_25" {
  command = plan

  assert {
    condition     = module.monitoring.policy.type == "TargetTrackingScaling"
    error_message = "La política debe ser TargetTrackingScaling."
  }

  assert {
    condition     = module.monitoring.policy.metric == "ASGAverageCPUUtilization"
    error_message = "La métrica debe ser ASGAverageCPUUtilization."
  }

  assert {
    condition     = module.monitoring.policy.target_value == 25
    error_message = "El objetivo de CPU debe ser 25 %."
  }

  assert {
    condition     = module.monitoring.policy.scale_in
    error_message = "La política debe permitir la reducción (disable_scale_in = false)."
  }
}

run "launch_template_monitoreo_e_imdsv2" {
  command = plan

  assert {
    condition     = module.portal.launch_template_settings.detailed_monitoring
    error_message = "La Launch Template debe habilitar monitoreo detallado."
  }

  assert {
    condition     = module.portal.launch_template_settings.http_tokens == "required" && module.portal.launch_template_settings.hop_limit == 1
    error_message = "IMDSv2 debe ser obligatorio con hop limit 1."
  }

  assert {
    condition     = module.portal.launch_template_settings.iam_instance_profile == "LabInstanceProfile"
    error_message = "Las instancias deben usar LabInstanceProfile."
  }
}

run "tipo_instancia_y_afinidad" {
  command = plan

  assert {
    condition     = module.portal.launch_template_settings.instance_type == "m7i-flex.large"
    error_message = "El tipo de instancia debe ser m7i-flex.large."
  }

  assert {
    condition     = module.portal.target_group_settings.stickiness_type == "lb_cookie" && module.portal.target_group_settings.stickiness_enabled
    error_message = "El Target Group debe tener afinidad lb_cookie habilitada."
  }

  assert {
    condition     = module.portal.target_group_settings.stickiness_seconds == 300
    error_message = "La afinidad debe durar 300 s."
  }
}

run "etapa1_sin_instancias" {
  command = plan

  variables {
    portal_enabled = false
  }

  assert {
    condition     = module.portal.min_size == 0 && module.portal.max_size == 0
    error_message = "Con portal_enabled = false el ASG debe quedar en min = max = 0."
  }
}

run "etapa2_capacidad_base" {
  command = plan

  variables {
    portal_enabled = true
  }

  assert {
    condition     = module.portal.min_size == 2 && module.portal.max_size == 3
    error_message = "Con portal_enabled = true el ASG debe quedar en min = 2 y max = 3."
  }
}

run "alb_solo_desde_operador" {
  command = plan

  assert {
    condition     = length(module.portal.alb_ingress_cidrs) == 1 && module.portal.alb_ingress_cidrs[0] == "203.0.113.10/32"
    error_message = "El SG del ALB solo debe admitir los /32 de operator_cidrs."
  }
}

run "alarmas_informativas_sin_acciones" {
  command = plan

  assert {
    condition     = alltrue([for n in values(module.monitoring.informative_alarm_actions) : n == 0])
    error_message = "Las alarmas informativas no deben tener acciones."
  }

  assert {
    condition     = length(module.monitoring.alarm_names) == 2
    error_message = "Deben existir exactamente dos alarmas informativas."
  }
}

run "coordinacion_plan_b" {
  command = plan

  assert {
    condition     = output.coordination.bucket == "na-u3-c50-a004-coord-abc123" && output.coordination.prefix == "na-u3-c50-a004/control"
    error_message = "El Portal debe usar el bucket del pipeline y el prefijo na-u3-c50-a004/control."
  }
}

# --- Rechazos esperados (validaciones de variables) ---

run "rechaza_capacidad_sobre_seis" {
  command = plan

  variables {
    max_size            = 5
    replacement_reserve = 2
  }

  expect_failures = [var.max_size]
}

run "rechaza_alb_abierto" {
  command = plan

  variables {
    operator_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.operator_cidrs]
}

run "rechaza_tres_origenes" {
  command = plan

  variables {
    operator_cidrs = ["203.0.113.10/32", "203.0.113.11/32", "203.0.113.12/32"]
  }

  expect_failures = [var.operator_cidrs]
}
