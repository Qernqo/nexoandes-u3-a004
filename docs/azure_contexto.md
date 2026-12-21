# Contexto Azure — diseño documentado, no implementado

| Dato | Valor |
|---|---|
| Estado | **No implementado en código.** Restricción heredada de U2, documentada desde esa entrega |
| Alcance en el examen | Revisión en código y documentación. **Sin** credenciales Azure, consultas a su API, `plan`, despliegue ni pruebas |
| Contexto operativo del examen | Solo AWS, desde el root `terraform/` y su state (`nexoandes/u3/aws/terraform.tfstate`) |

## 1. Procedencia

- **U2** (`Qernqo/nexoandes-u2-a004`, tag `entrega-u2`): el encargo contemplaba un Portal v1 en una VM Linux de Azure.
  La entrega lo dejó **fuera del alcance práctico** y lo registró como restricción en la bitácora de la Ficha y en el
  README (§2: «Azure: el encargo contempla un Portal v1 en VM Linux. En esta entrega quedó fuera del alcance
  práctico»). El `terraform/main.tf` de U2 lo indica en su encabezado. No se escribió código `azurerm`.
- **U3** (`Qernqo/nexoandes-u3-a004`, tag `entrega-u3`): conservó la restricción sin crear código Azure
  (`README.md` §10 y encabezado de `terraform/main.tf`).
- **Examen:** la definición Azure «heredada» que se conserva es esta documentación. No se crea código nuevo para
  presentarlo como heredado: hacerlo sería atribuir a U2 algo que no ocurrió.

## 2. Qué definiría la implementación Azure (diseño, v1)

| Aspecto | Diseño previsto |
|---|---|
| Root separado | `terraform-azure/` con su propio `versions.tf`, `providers.tf` y `terraform.tfvars`; **ningún** módulo, variable ni output compartido con `terraform/` |
| Provider | `hashicorp/azurerm` (`~> 4.0`), bloque `features {}`; autenticación por service principal u OIDC del pipeline, en un job y entorno de aprobación propios |
| State propio | Backend `azurerm` (Storage Account + contenedor `tfstate`, clave `nexoandes/u2/azure/terraform.tfstate`), con bloqueo por *lease* del blob; distinto del bucket S3 de AWS |
| Red | Resource group `na-u2-c50-a004-rg`, VNet `10.104.0.0/16` (sin solapamiento con la VPC AWS `10.4.0.0/16`), subredes por zona y NSG que admita 80 solo desde la IP del operador |
| Balanceador | Azure Load Balancer Standard con IP pública, sonda HTTP `/health` y regla 80 |
| Escalado | Virtual Machine Scale Set Linux (Ubuntu 24.04) con `custom_data` del Portal **v1**, mínimo 2 instancias en zonas distintas y regla de autoescalado por CPU media (Azure Monitor) |
| Portal | Versión funcional **v1** (paquete U2), parametrizada igual que en AWS (`student`, `course`, `x`, `app_version`, `build`) |
| Pipeline | Workflow separado (`infra-azure.yml`) disparado solo por cambios en `terraform-azure/`; nunca en el mismo job ni con el mismo state que AWS |
| Relación con AWS | **Ninguna**: sin conectividad, peering, DNS común ni failover entre nubes |

## 3. Por qué no existe en código

U2 se ejecutó sin práctica en Azure, por lo que la definición quedó como restricción documentada en su Ficha y
README. Las unidades siguientes y el examen se concentran en AWS; el
examen no exige desplegar, autenticar ni consultar Azure.

## 4. Separación verificable respecto de AWS

El root `terraform/` declara solo los providers `hashicorp/aws` y `hashicorp/random`, y sus módulos son
`aws_network`, `aws_portal`, `aws_monitoring` (y `aws_coordination`, retirado del state por el plan B de U3). El
pipeline (`.github/workflows/infra-u3.yml`) solo usa credenciales AWS. Comprobación ejecutada el 2026-12-21 a las
01:31:44 UTC sobre el commit de partida `bdff18d`:

```text
$ grep -rniE "azurerm|azure" terraform/ .github/ || echo "sin referencias Azure en el root AWS"
terraform/main.tf:3:# entrada/cómputo (aws_portal) y monitoreo/política (aws_monitoring). Azure: restricción heredada de U2 (no implementado);
terraform/main.tf:4:# U3 no lo afecta y no se crea código Azure.
```

Las dos coincidencias son **comentarios** que declaran la restricción; no hay provider `azurerm`, recursos, módulos,
variables ni secretos Azure. En consecuencia, ninguna entrada o módulo del cambio `et` puede alterar Azure, y el plan
autorizado del examen se limita al provider AWS.

## 5. Lo que no se hace en el examen

- No hay credenciales Azure en el repositorio, el pipeline ni el equipo del operador.
- No se ejecutan `terraform init/plan/apply` sobre Azure ni consultas a su API.
- No hay evidencia operativa nueva de Azure; las referencias de U2 documentan la procedencia, no son consultas actuales.
- El diagrama del examen representa Azure en un recuadro aparte, como «diseño documentado, no implementado», sin
  conexiones con AWS.
