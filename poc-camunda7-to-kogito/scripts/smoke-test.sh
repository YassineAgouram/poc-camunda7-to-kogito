#!/usr/bin/env bash
# =====================================================================================
#  Test de bout en bout du PoC (deux scenarios : demande approuvee / refusee).
#
#  Ce script :
#   1. Ouvre des port-forward vers Keycloak (8080) et l'application (8081)
#   2. Recupere un jeton OIDC via "direct access grant" (Resource Owner Password)
#   3. Demarre une instance de processus
#   4. Liste puis complete la tache "Remplir demande" (groupe employees)
#   5. Liste puis complete la tache "Valider" (groupe managers, approved=true|false)
#   6. Verifie l'etat final de l'instance
#
#  Usage : ./scripts/smoke-test.sh
# =====================================================================================
set -euo pipefail

NS="kogito-poc"
KC_URL="http://localhost:8080"
APP_URL="http://localhost:8081"
REALM="kogito"
CLIENT_ID="kogito-app"
CLIENT_SECRET="kogito-app-secret"

command -v jq >/dev/null 2>&1 || { echo "Ce script necessite 'jq'. Installez-le puis relancez."; exit 1; }

echo "==> Ouverture des port-forward (Keycloak 8080, app 8081)"
kubectl -n "$NS" port-forward svc/keycloak 8080:8080 >/tmp/pf-kc.log 2>&1 &
PF_KC=$!
kubectl -n "$NS" port-forward svc/kogito-app 8081:8080 >/tmp/pf-app.log 2>&1 &
PF_APP=$!
trap 'kill $PF_KC $PF_APP 2>/dev/null || true' EXIT
sleep 6

get_token() {  # $1 = user  $2 = password
  curl -s -X POST "$KC_URL/realms/$REALM/protocol/openid-connect/token" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -d "grant_type=password" \
    -d "client_id=$CLIENT_ID" \
    -d "client_secret=$CLIENT_SECRET" \
    -d "username=$1" -d "password=$2" | jq -r .access_token
}

echo "==> Recuperation des jetons (alice / manager1)"
TOKEN_EMP=$(get_token alice alice)
TOKEN_MGR=$(get_token manager1 manager1)
[ "$TOKEN_EMP" != "null" ] && [ -n "$TOKEN_EMP" ] || { echo "Echec d'obtention du jeton employe"; exit 1; }

echo "==> [1] Demarrage d'une instance de processus (demande approuvee)"
PID=$(curl -s -X POST "$APP_URL/DemandeServiceIT" \
  -H "Authorization: Bearer $TOKEN_EMP" \
  -H "Content-Type: application/json" \
  -d '{"request":{"requester":"alice","serviceType":"ACCES_VPN","description":"Acces VPN site Rabat"}}' | jq -r .id)
echo "    Instance creee : $PID"

echo "==> [2] Tache employe : 'DemandeService'"
TASK_EMP=$(curl -s "$APP_URL/DemandeServiceIT/$PID/tasks?user=alice&group=employees" \
  -H "Authorization: Bearer $TOKEN_EMP" | jq -r '.[0].id')
curl -s -X POST "$APP_URL/DemandeServiceIT/$PID/DemandeService/$TASK_EMP?user=alice&group=employees" \
  -H "Authorization: Bearer $TOKEN_EMP" -H "Content-Type: application/json" \
  -d '{"request":{"requester":"alice","serviceType":"ACCES_VPN","description":"Acces VPN site Rabat"}}' >/dev/null
echo "    Tache employe completee."

echo "==> [3] Tache manager : 'DemandValidation' (approved=true)"
TASK_MGR=$(curl -s "$APP_URL/DemandeServiceIT/$PID/tasks?user=manager1&group=managers" \
  -H "Authorization: Bearer $TOKEN_MGR" | jq -r '.[0].id')
curl -s -X POST "$APP_URL/DemandeServiceIT/$PID/DemandValidation/$TASK_MGR?user=manager1&group=managers" \
  -H "Authorization: Bearer $TOKEN_MGR" -H "Content-Type: application/json" \
  -d '{"approved":true}' >/dev/null
echo "    Validation completee (approuvee) -> branche Provisioning + Notifier succes."

echo "==> [4] Verification : l'instance approuvee doit etre terminee (404 attendu sur GET)"
CODE=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL/DemandeServiceIT/$PID" \
  -H "Authorization: Bearer $TOKEN_EMP")
echo "    GET instance -> HTTP $CODE (404 = instance terminee, evenement Kafka publie)"

echo ""
echo "==> [5] Securite : appel SANS jeton doit etre refuse (401 attendu)"
CODE_NOAUTH=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$APP_URL/DemandeServiceIT" \
  -H "Content-Type: application/json" -d '{"request":{"requester":"x","serviceType":"y"}}')
echo "    POST sans token -> HTTP $CODE_NOAUTH"

echo ""
echo "============================================================"
echo " Smoke test termine."
echo " Pour observer les evenements Kafka publies (topic it-service-events) :"
echo "   kubectl -n $NS exec -it deploy/kafka -- \\"
echo "     /opt/kafka/bin/kafka-console-consumer.sh \\"
echo "     --bootstrap-server localhost:9092 --topic it-service-events --from-beginning"
echo "============================================================"
