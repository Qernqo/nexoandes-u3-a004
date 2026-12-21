# Pruebas IaC del cambio et (Examen Transversal), con terraform.tfvars del cambio:
# portal_package = "et", portal_version = "et", asg_release = "et", cpu_target = 40, 600 s · 90 % · 2.
# mock_provider simula AWS y random; todas las ejecuciones usan command = plan.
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

variables {
  ami_id            = "ami-0123456789abcdef0"
  build_ref         = "abc1234"
  operator_cidrs    = ["203.0.113.10/32"]
  coord_bucket_name = "na-u3-c50-a004-coord-abc123"
}

run "et_politica_cpu_media_40" {
  command = plan

  assert {
    condition     = module.monitoring.policy.metric == "ASGAverageCPUUtilization" && module.monitoring.policy.target_value == 40
    error_message = "La política debe usar ASGAverageCPUUtilization con objetivo 40 %."
  }

  assert {
    condition     = module.monitoring.policy.scale_in
    error_message = "La política debe permitir la reducción."
  }
}

run "et_nombre_asg_y_plantilla" {
  command = plan

  assert {
    condition     = module.portal.asg_name == "na-u3-c50-a004-asg-et"
    error_message = "Con asg_release = \"et\" el ASG debe llamarse na-u3-c50-a004-asg-et."
  }

  assert {
    condition     = module.portal.portal_template == "user_data_et.sh.tpl"
    error_message = "Con portal_package = \"et\" debe usarse la plantilla user_data_et.sh.tpl."
  }

  assert {
    condition     = length(module.portal.user_data_parts) == 2 && startswith(module.portal.user_data_parts[0], "envoltorio: drop-in")
    error_message = "El paquete et debe entregarse con el envoltorio: drop-in de permisos del venv + plantilla sin modificar."
  }

  assert {
    condition     = output.compute.portal_package == "et" && output.compute.portal_version == "et" && output.context.portal_version == "et"
    error_message = "Las salidas deben identificar el paquete et y la versión et."
  }
}

run "et_capacidad_y_continuidad" {
  command = plan

  variables {
    portal_enabled = true
  }

  assert {
    condition     = module.portal.min_size == 2 && module.portal.max_size == 3
    error_message = "El ASG debe quedar en mínimo 2 y máximo 3."
  }

  assert {
    condition     = module.portal.asg_settings.min_elb_capacity == 2
    error_message = "Con el Portal habilitado, min_elb_capacity debe ser 2 (dos destinos healthy del grupo nuevo antes de retirar el anterior)."
  }

  assert {
    condition     = module.portal.asg_settings.wait_for_capacity_timeout == "15m"
    error_message = "La espera de capacidad del reemplazo debe ser 15m."
  }

  assert {
    condition     = module.portal.asg_settings.health_check_type == "ELB" && module.portal.asg_settings.health_check_grace_period == 300
    error_message = "Se conservan la salud ELB y la gracia de 300 s."
  }
}

run "et_etapa1_sin_espera_elb" {
  command = plan

  variables {
    portal_enabled = false
  }

  assert {
    condition     = module.portal.asg_settings.min_elb_capacity == 0 && module.portal.min_size == 0
    error_message = "En la etapa 1 (sin instancias) min_elb_capacity debe ser 0."
  }
}

# --- Rechazos esperados ---

run "rechaza_paquete_desconocido" {
  command = plan

  variables {
    portal_package   = "u4"
    max_load_seconds = 300
    max_cpu_percent  = 70
  }

  expect_failures = [var.portal_package]
}

run "rechaza_carga_700_con_et" {
  command = plan

  variables {
    max_load_seconds = 700
  }

  expect_failures = [var.max_load_seconds]
}

run "rechaza_carga_400_con_u3" {
  command = plan

  variables {
    portal_package   = "u3"
    portal_version   = "u3-0.1.2"
    asg_release      = ""
    max_load_seconds = 400
    max_cpu_percent  = 70
  }

  expect_failures = [var.max_load_seconds]
}

run "rechaza_asg_release_invalido" {
  command = plan

  variables {
    asg_release = "ET_2"
  }

  expect_failures = [var.asg_release]
}
