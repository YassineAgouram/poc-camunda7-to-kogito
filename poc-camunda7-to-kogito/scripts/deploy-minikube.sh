#!/usr/bin/env bash
# =====================================================================================
#  Deploiement du PoC Camunda 7 -> Kogito sur un cluster Minikube local.
#
#  Etapes :
#   1. Pointe le client Docker vers le daemon interne de Minikube
#   2. Construit le JAR Quarkus (fast-jar)
#   3. Construit l'image conteneur DANS Minikube (pas de registry necessaire)
#   4. Applique les manifestes K8s (namespace, middleware, securite, application)
#   5. Attend que tous les deploiements soient prets
#
#  Pre-requis : minikube, kubectl, docker, JDK 17, Maven (ou ./mvnw)
#  Usage : ./scripts/deploy-minikube.sh
# =====================================================================================
set -euo pipefail

NS="kogito-poc"
IMAGE="poc-camunda7-to-kogito:1.0.0"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> [0/6] Verification de Minikube"
if ! minikube status >/dev/null 2>&1; then
  echo "    Minikube n'est pas demarre. Lancement (avec CNI calico pour les NetworkPolicies)..."
  minikube start --cni=calico --memory=6144 --cpus=4
fi

echo "==> [1/6] Connexion du client Docker au daemon de Minikube"
eval "$(minikube docker-env)"

echo "==> [2/6] Build du JAR Quarkus (fast-jar)"
if [ -x ./mvnw ]; then MVN=./mvnw; else MVN=mvn; fi
$MVN -q -DskipTests clean package

echo "==> [3/6] Build de l'image conteneur dans Minikube : $IMAGE"
docker build -f src/main/docker/Dockerfile.jvm -t "$IMAGE" .

echo "==> [4/6] Application des manifestes : namespace + middleware"
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/10-postgres.yaml
kubectl apply -f k8s/20-kafka.yaml

echo "==> [4b] Import du realm Keycloak via ConfigMap"
kubectl create configmap keycloak-realm \
  --from-file=realm-export.json=keycloak/realm-export.json \
  -n "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f k8s/30-keycloak.yaml

echo "==> [5/6] Attente du middleware (Postgres, Kafka, Keycloak)"
kubectl -n "$NS" rollout status deploy/postgres --timeout=180s
kubectl -n "$NS" rollout status deploy/kafka     --timeout=180s
kubectl -n "$NS" rollout status deploy/keycloak  --timeout=240s

echo "==> [6/6] Deploiement de l'application + securite reseau"
kubectl apply -f k8s/40-app.yaml
kubectl apply -f k8s/50-networkpolicy.yaml || echo "    (NetworkPolicies ignorees : CNI non compatible)"
kubectl -n "$NS" rollout status deploy/kogito-app --timeout=240s

echo ""
echo "============================================================"
echo " Deploiement termine."
echo " Etape suivante : ./scripts/smoke-test.sh"
echo "============================================================"
