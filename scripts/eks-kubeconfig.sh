#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:=us-east-1}"

CLUSTER_NAME="$(terraform output -raw cluster_name)"
echo "Updating kubeconfig for cluster: $CLUSTER_NAME"
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION"

kubectl cluster-info
kubectl get nodes -o wide
