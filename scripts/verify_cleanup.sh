#!/usr/bin/env bash
# Comprobación INDEPENDIENTE de limpieza en AWS (E08), por categoría de recurso y en AMBAS
# regiones del límite docente (us-east-1 y us-west-2).
# Uso: verify_cleanup.sh <prefijo>      ej.: verify_cleanup.sh na-u3-c50-a004
# Devuelve 0 si no queda ningún recurso evaluado; 1 si alguno sigue presente.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"
require_tools aws jq

PREFIX=${1:?prefijo requerido}
STUDENT=$(echo "$PREFIX" | awk -F- '{print $4}')
# Ambos nombres posibles del grupo (base y versión et) más cualquier <prefijo>-asg-* que exista.
ASG_CANDIDATES=$( { printf '%s\n' "$PREFIX-asg" "$PREFIX-asg-et"; asg_names "$PREFIX"; } | sort -u)
present=0

check() {
  local label=$1 value=$2
  value=$(tr '\t\n' '  ' <<<"$value" | sed 's/ *$//')
  if [ -z "$value" ] || [ "$value" = "None" ] || [ "$value" = "0" ]; then
    printf '%-46s ELIMINADO\n' "$label"
  else
    printf '%-46s PRESENTE -> %s\n' "$label" "$value"
    present=1
  fi
}

echo "Comprobación de limpieza AWS | prefijo $PREFIX | $(utc)"
for r in "${REGIONS[@]}"; do
  echo
  echo "== Región $r"
  check "[$r] EC2 no terminadas ($PREFIX-ec2)" "$(aws ec2 describe-instances --region "$r" \
    --filters "Name=tag:Name,Values=$PREFIX-ec2" "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" \
    --query 'Reservations[].Instances[].InstanceId' --output text)"
  for ASG in $ASG_CANDIDATES; do
    check "[$r] Auto Scaling Group $ASG" "$(aws autoscaling describe-auto-scaling-groups --region "$r" \
      --auto-scaling-group-names "$ASG" --query 'AutoScalingGroups[].AutoScalingGroupName' --output text)"
    check "[$r] Política de escalamiento ($ASG)" "$(aws autoscaling describe-policies --region "$r" \
      --auto-scaling-group-name "$ASG" --query 'ScalingPolicies[].PolicyName' --output text 2>/dev/null)"
  done
  check "[$r] Otros ASG $PREFIX-asg*" "$(aws autoscaling describe-auto-scaling-groups --region "$r" \
    --query "AutoScalingGroups[?starts_with(AutoScalingGroupName, '$PREFIX-asg')].AutoScalingGroupName" --output text)"
  check "[$r] Launch Template" "$(aws ec2 describe-launch-templates --region "$r" \
    --filters "Name=launch-template-name,Values=$PREFIX-lt" --query 'LaunchTemplates[].LaunchTemplateId' --output text)"
  check "[$r] Application Load Balancer" "$(aws elbv2 describe-load-balancers --region "$r" \
    --query "LoadBalancers[?LoadBalancerName=='$PREFIX-alb'].LoadBalancerName" --output text)"
  check "[$r] Target Group" "$(aws elbv2 describe-target-groups --region "$r" \
    --query "TargetGroups[?TargetGroupName=='$PREFIX-tg'].TargetGroupName" --output text)"
  check "[$r] Security Groups" "$(aws ec2 describe-security-groups --region "$r" \
    --filters "Name=group-name,Values=$PREFIX-sg-*" --query 'SecurityGroups[].GroupId' --output text)"
  check "[$r] VPC" "$(aws ec2 describe-vpcs --region "$r" --filters "Name=tag:Name,Values=$PREFIX-aws-vpc" \
    --query 'Vpcs[].VpcId' --output text)"
  check "[$r] Subredes" "$(aws ec2 describe-subnets --region "$r" --filters "Name=tag:Name,Values=$PREFIX-subnet-*" \
    --query 'Subnets[].SubnetId' --output text)"
  check "[$r] Internet Gateway" "$(aws ec2 describe-internet-gateways --region "$r" \
    --filters "Name=tag:Name,Values=$PREFIX-igw" --query 'InternetGateways[].InternetGatewayId' --output text)"
  check "[$r] Volúmenes EBS del Portal" "$(aws ec2 describe-volumes --region "$r" \
    --filters "Name=tag:Name,Values=$PREFIX-ec2" --query 'Volumes[].VolumeId' --output text)"
  check "[$r] ENI del Portal" "$(aws ec2 describe-network-interfaces --region "$r" \
    --filters "Name=tag:Name,Values=$PREFIX-ec2" --query 'NetworkInterfaces[].NetworkInterfaceId' --output text)"
  check "[$r] Alarmas de la política (TargetTracking)" "$(aws cloudwatch describe-alarms --region "$r" \
    --alarm-name-prefix "TargetTracking-$PREFIX-asg" --query 'MetricAlarms[].AlarmName' --output text)"
  # shellcheck disable=SC2046
  check "[$r] Alarmas informativas" "$(aws cloudwatch describe-alarms --region "$r" \
    --alarm-names $(informative_alarms "$PREFIX") --query 'MetricAlarms[].AlarmName' --output text)"
  check "[$r] Panel CloudWatch" "$(aws cloudwatch list-dashboards --region "$r" \
    --dashboard-name-prefix "$PREFIX-panel" --query 'DashboardEntries[].DashboardName' --output text)"
done

echo
echo "== S3 (global)"
check "Bucket de coordinación $PREFIX-coord-*" "$(aws s3api list-buckets \
  --query "Buckets[?starts_with(Name, '$PREFIX-coord')].Name" --output text)"

echo
echo "Consulta complementaria por tags (alumno=$STUDENT, fase=U3). La API de etiquetas puede"
echo "mostrar por unos minutos recursos ya eliminados; prevalecen las consultas anteriores."
for r in "${REGIONS[@]}"; do
  aws resourcegroupstaggingapi get-resources --region "$r" --tag-filters "Key=alumno,Values=$STUDENT" "Key=fase,Values=U3" \
    --query 'ResourceTagMappingList[].ResourceARN' --output text 2>&1 | mask_account || true
done

echo
if [ "$present" -eq 0 ]; then
  echo "RESULTADO: sin recursos evaluados presentes ($(utc))"
else
  echo "RESULTADO: quedan recursos presentes ($(utc)) — revisar antes de afirmar limpieza"
fi
exit "$present"
