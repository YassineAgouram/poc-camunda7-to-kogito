#!/usr/bin/env bash
# =====================================================================================
#  Suppression complete du PoC (supprime le namespace kogito-poc et tout son contenu).
#  Usage : ./scripts/undeploy.sh
# =====================================================================================
set -euo pipefail
NS="kogito-poc"

echo "==> Suppression du namespace $NS (PVC, deploiements, services, secrets...)"
kubectl delete namespace "$NS" --ignore-not-found=true

echo "==> Termine. Pour tout arreter : minikube stop"
