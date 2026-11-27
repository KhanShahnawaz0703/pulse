#!/usr/bin/env bash
set -euo pipefail

REGIONS=$(aws ec2 describe-regions --query 'Regions[].RegionName' --output text)

for region in $REGIONS; do

  running=$(aws ec2 describe-instances --region "$region" \
    --filters Name=instance-state-name,Values=running \
    --query 'length(Reservations[].Instances[])' --output text)

  volumes=$(aws ec2 describe-volumes --region "$region" \
    --filters Name=status,Values=available \
    --query 'length(Volumes)' --output text)

  echo "$region: $running EC2 | $volumes idle volumes"

done
