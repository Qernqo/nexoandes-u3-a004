#!/usr/bin/env bash
# shellcheck disable=SC2016  # consultas JMESPath con literales `...` intencionales
# Consulta INDEPENDIENTE al proveedor (AWS CLI, sin Terraform) + muestras HTTP /api/check.
# Registro con hora UTC y cuenta enmascarada para E03, E05, E07 y antes de E08.
# Del bucket de coordinación SOLO se listan claves: nunca se lee operator.json.
#
# Uso: capture_state.sh <prefijo> <etiqueta>
#   ej.: capture_state.sh na-u3-c50-a004 E03_base_operativa
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq curl

PREFIX=${1:?prefijo requerido}
LABEL=${2:?etiqueta requerida}
OUT="$(evid_dir)/$(stamp)_${LABEL}_estado.txt"
ASG=$(asg_name "$PREFIX")
ALL_ASG=$(asg_names "$PREFIX" | tr '\n' ' ')

section() { printf '\n===== %s =====\n' "$1"; }

{
  echo "Registro: $LABEL | prefijo: $PREFIX | generado: $(utc)"
  section "Contexto (cuenta enmascarada)"
  aws sts get-caller-identity --query '{Cuenta:Account,Arn:Arn}' --output table
  echo "Región: ${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region)}}"

  section "Inventario EC2 no terminadas por región (límite docente 6, sumando regiones)"
  for r in "${REGIONS[@]}"; do
    echo "-- $r"
    aws ec2 describe-instances --region "$r" \
      --filters "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" \
      --query 'Reservations[].Instances[].{ID:InstanceId,Estado:State.Name,Tipo:InstanceType,Nombre:Tags[?Key==`Name`]|[0].Value}' \
      --output table
  done

  section "VPC y subredes"
  VPC=$(aws ec2 describe-vpcs --filters "Name=tag:Name,Values=$PREFIX-aws-vpc" --query 'Vpcs[0].VpcId' --output text)
  aws ec2 describe-vpcs --vpc-ids "$VPC" \
    --query 'Vpcs[].{VPC:VpcId,CIDR:CidrBlock,Alumno:Tags[?Key==`alumno`]|[0].Value,Curso:Tags[?Key==`curso`]|[0].Value,Fase:Tags[?Key==`fase`]|[0].Value}' --output table
  aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC" \
    --query 'Subnets[].{Subred:SubnetId,Nombre:Tags[?Key==`Name`]|[0].Value,CIDR:CidrBlock,Zona:AvailabilityZone}' --output table

  section "Entrada de tráfico: ALB, Target Group (salud y afinidad) y destinos"
  aws elbv2 describe-load-balancers --names "$PREFIX-alb" \
    --query 'LoadBalancers[].{Nombre:LoadBalancerName,DNS:DNSName,Estado:State.Code,Zonas:join(`,`,AvailabilityZones[].ZoneName)}' --output table
  TG=$(tg_arn "$PREFIX")
  aws elbv2 describe-target-groups --target-group-arns "$TG" \
    --query 'TargetGroups[].{TG:TargetGroupName,Ruta:HealthCheckPath,Intervalo:HealthCheckIntervalSeconds,Timeout:HealthCheckTimeoutSeconds,Healthy:HealthyThresholdCount,Unhealthy:UnhealthyThresholdCount}' --output table
  aws elbv2 describe-target-group-attributes --target-group-arn "$TG" \
    --query 'Attributes[?starts_with(Key, `stickiness`) || Key==`deregistration_delay.timeout_seconds`].{Atributo:Key,Valor:Value}' --output table
  aws elbv2 describe-target-health --target-group-arn "$TG" \
    --query 'TargetHealthDescriptions[].{Instancia:Target.Id,Estado:TargetHealth.State,Motivo:TargetHealth.Reason}' --output table
  SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$PREFIX-sg-alb" --query 'SecurityGroups[0].GroupId' --output text)
  echo "Orígenes HTTP 80 del SG del ALB:"
  aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$SG" \
    --query 'SecurityGroupRules[?!IsEgress].{Puerto:FromPort,Origen:CidrIpv4}' --output table

  section "Auto Scaling Group $ASG"
  echo "Grupos del Portal presentes: ${ALL_ASG:-ninguno}"
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[].{Grupo:AutoScalingGroupName,Creado:CreatedTime,LT:LaunchTemplate.LaunchTemplateName}' --output table
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[].{Min:MinSize,Deseada:DesiredCapacity,Max:MaxSize,Salud:HealthCheckType,Gracia:HealthCheckGracePeriod,Calentamiento:DefaultInstanceWarmup,LTVersion:LaunchTemplate.Version}' --output table
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].Instances[].{Instancia:InstanceId,Zona:AvailabilityZone,Ciclo:LifecycleState,Salud:HealthStatus,LT:LaunchTemplate.Version,Tipo:InstanceType}' --output table

  section "Política de escalamiento y alarmas"
  aws autoscaling describe-policies --auto-scaling-group-name "$ASG" \
    --query 'ScalingPolicies[].{Politica:PolicyName,Tipo:PolicyType,Metrica:TargetTrackingConfiguration.PredefinedMetricSpecification.PredefinedMetricType,Objetivo:TargetTrackingConfiguration.TargetValue}' --output table
  aws cloudwatch describe-alarms --alarm-name-prefix "$(policy_alarm_prefix "$PREFIX" "$ASG")" \
    --query 'MetricAlarms[].{Alarma:AlarmName,Umbral:Threshold,Periodos:EvaluationPeriods,Periodo:Period}' --output table
  aws cloudwatch describe-alarms --alarm-name-prefix "$(policy_alarm_prefix "$PREFIX" "$ASG")" \
    --query 'MetricAlarms[].{Alarma:AlarmName,Estado:StateValue,Desde:StateUpdatedTimestamp}' --output table
  # shellcheck disable=SC2046
  aws cloudwatch describe-alarms --alarm-names $(informative_alarms "$PREFIX") \
    --query 'MetricAlarms[].{Alarma:AlarmName,Estado:StateValue,AccionesHabilitadas:ActionsEnabled,Acciones:length(AlarmActions)}' --output table
  aws cloudwatch list-dashboards --dashboard-name-prefix "$PREFIX-panel" \
    --query 'DashboardEntries[].{Panel:DashboardName,Modificado:LastModified}' --output table

  section "Instancias EC2 del Portal (incluye terminadas recientes)"
  aws ec2 describe-instances --filters "Name=tag:Name,Values=$PREFIX-ec2" \
    --query 'Reservations[].Instances[].{ID:InstanceId,Estado:State.Name,Zona:Placement.AvailabilityZone,IPPrivada:PrivateIpAddress,Lanzada:LaunchTime,Grupo:Tags[?Key==`aws:autoscaling:groupName`]|[0].Value,Version:Tags[?Key==`portal_version`]|[0].Value,Build:Tags[?Key==`build_ref`]|[0].Value}' --output table

  section "Actividades del ASG (últimas 10)"
  aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --max-items 10 \
    --query 'Activities[].{Inicio:StartTime,Estado:StatusCode,Descripcion:Description}' --output table

  section "Bucket de coordinación (solo claves; nunca se lee el contenido)"
  B=$(coord_bucket "$PREFIX")
  echo "Bucket: $B | prefijo: $PREFIX/control/"
  if [ -n "$B" ] && [ "$B" != "None" ]; then
    aws s3api list-objects-v2 --bucket "$B" --prefix "$PREFIX/control/" \
      --query 'Contents[].{Clave:Key,Bytes:Size,Modificado:LastModified}' --output table
  fi

  section "Comprobación funcional /api/check por el endpoint (sin accountId)"
  DNS=$(alb_dns "$PREFIX")
  echo "Endpoint: http://$DNS"
  body=$(mktemp)
  for _ in 1 2 3 4 5 6; do
    code=$(curl -sS --max-time 5 -o "$body" -w '%{http_code}' "http://$DNS/api/check" 2>/dev/null) || code="${code:-000}"
    json=$(jq -c '{response_utc,functional,app_version,build,phase,package_version,student,course,x,id:.identity.instanceId,az:.identity.availabilityZone,ip:.identity.privateIp}' "$body" 2>/dev/null) \
      || json="(sin respuesta JSON: ¿IP no autorizada en operator_cidrs?)"
    echo "HTTP $code $json"
    sleep 2
  done
  rm -f "$body"
} 2>&1 | mask_account | tee "$OUT"

echo
echo "Registro guardado en: $OUT"
