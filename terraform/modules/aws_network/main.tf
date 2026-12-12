# Módulo aws_network: VPC 10.X.0.0/16, dos subredes públicas en zonas fijas
# (us-east-1a y us-east-1b, validadas por el docente para m7i-flex.large),
# Internet Gateway y tabla de rutas (10.X.0.0/16 local; 0.0.0.0/0 -> IGW).
# No se crea NAT Gateway: las EC2 usan IP pública + IGW para el bootstrap.

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name_prefix}-aws-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-igw"
  }
}

locals {
  # Clave estable (a, b) => { cidr, az }. Fijar la zona evita que un cambio en la
  # lista de zonas disponibles reordene las subredes y fuerce su reemplazo.
  subnets = {
    for i, key in ["a", "b"] : key => {
      cidr = var.subnet_cidrs[i]
      az   = var.availability_zones[i]
    }
  }
}

resource "aws_subnet" "public" {
  for_each = local.subnets

  vpc_id                  = aws_vpc.this.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.name_prefix}-subnet-${each.key}"
    tipo = "publica"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.name_prefix}-rt-public"
  }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# SG por defecto de la VPC sin reglas: ningún recurso lo usa y así no admite tráfico
# implícito (control CKV2_AWS_12). Terraform lo adopta y le quita las reglas por defecto.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-default-cerrado"
  }
}
