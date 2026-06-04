# PoC — Migration Camunda 7 → Kogito (Quarkus + Kafka + PostgreSQL + Keycloak)

Proof of Concept de migration du processus **`DemandeServiceIT`** depuis **Camunda 7** vers **Apache KIE / Kogito**, exécuté sur **Quarkus**, persisté sur **PostgreSQL**, événementiel via **Kafka**, sécurisé par **Keycloak (OIDC)** — déployable sur un cluster **Minikube** local.

> Réalisé dans le cadre de la migration Camunda 7 → Kogito chez Orange Business, en s'appuyant sur le backlog fourni (EPIC 1/2/3).

---

## 1. Stack & versions

| Composant | Version |
|---|---|
| Apache KIE / Kogito | 10.1.0 |
| Quarkus | 3.15.1 (LTS) |
| Java | 17 |
| PostgreSQL | 16 |
| Kafka | 3.8 (mode KRaft) |
| Keycloak | 25.0.6 |

## 2. Pré-requis

- JDK 17, Maven 3.9+ (ou le wrapper `./mvnw`)
- Docker
- `minikube` et `kubectl`
- `jq` et `curl` (pour le smoke test)

---

## 3. Deux façons d'exécuter le PoC

### Option A — Démo rapide en local (`mvn quarkus:dev`)

La plus simple pour valider la migration. Quarkus **Dev Services** démarre automatiquement PostgreSQL, Kafka et Keycloak (conteneurs éphémères, Docker requis) :

```bash
mvn quarkus:dev
```

L'application écoute sur `http://localhost:8080`. Récupérez un token puis appelez l'API (voir §5). Le realm `kogito` est importé depuis `keycloak/realm-export.json`.

### Option B — Cluster Minikube complet

Reproduit l'architecture cible (middleware déployé, sécurité réseau, image conteneurisée) :

```bash
# 1. (si besoin) démarrer Minikube avec un CNI qui applique les NetworkPolicies
minikube start --cni=calico --memory=6144 --cpus=4

# 2. build + déploiement de bout en bout
./scripts/deploy-minikube.sh

# 3. test fonctionnel automatique (token + flux approuvé + contrôle sécurité)
./scripts/smoke-test.sh

# 4. nettoyage
./scripts/undeploy.sh
```

Le script `deploy-minikube.sh` : connecte Docker au daemon Minikube, build le JAR, build l'image dans Minikube, applique `k8s/00→50`, importe le realm Keycloak en ConfigMap, et attend les rollouts.

---

## 4. Comptes Keycloak (realm `kogito`)

| Utilisateur | Mot de passe | Rôle | Usage |
|---|---|---|---|
| `alice` | `alice` | `employees` | remplir la demande |
| `manager1` | `manager1` | `managers` | valider la demande |
| `manager2` | `manager2` | `managers` | valider la demande |
| `admin` | `admin` | `employees`+`managers` | tout |

Client confidentiel : `kogito-app` / secret `kogito-app-secret` (direct access grant activé pour le PoC).

---

## 5. Parcours fonctionnel (API REST générée)

> Remplacez `BASE` par `http://localhost:8080` (option A) ou `http://localhost:8081` (option B, après port-forward — fait automatiquement par le smoke test).

```bash
# 1) Obtenir un token employé
TOKEN=$(curl -s -X POST "http://localhost:8080/realms/kogito/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=kogito-app -d client_secret=kogito-app-secret \
  -d username=alice -d password=alice | jq -r .access_token)

# 2) Démarrer une demande
PID=$(curl -s -X POST "$BASE/DemandeServiceIT" -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"request":{"requester":"alice","serviceType":"ACCES_VPN","description":"VPN Rabat"}}' | jq -r .id)

# 3) Compléter la tâche employé
TID=$(curl -s "$BASE/DemandeServiceIT/$PID/tasks?user=alice&group=employees" \
  -H "Authorization: Bearer $TOKEN" | jq -r '.[0].id')
curl -s -X POST "$BASE/DemandeServiceIT/$PID/DemandeService/$TID?user=alice&group=employees" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"request":{"requester":"alice","serviceType":"ACCES_VPN","description":"VPN Rabat"}}'

# 4) Valider (manager) — approved=true => Provisioning + Notifier succès
MTOKEN=$(curl -s -X POST "http://localhost:8080/realms/kogito/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=kogito-app -d client_secret=kogito-app-secret \
  -d username=manager1 -d password=manager1 | jq -r .access_token)
MTID=$(curl -s "$BASE/DemandeServiceIT/$PID/tasks?user=manager1&group=managers" \
  -H "Authorization: Bearer $MTOKEN" | jq -r '.[0].id')
curl -s -X POST "$BASE/DemandeServiceIT/$PID/DemandValidation/$MTID?user=manager1&group=managers" \
  -H "Authorization: Bearer $MTOKEN" -H "Content-Type: application/json" \
  -d '{"approved":true}'
```

Mettez `"approved":false` pour suivre la branche **Notifier refus**. Un appel **sans** token renvoie **401** (sécurité OIDC).

---

## 6. Structure du projet

```
poc-camunda7-to-kogito/
├── pom.xml                        # Kogito 10.1.0 / Quarkus 3.15.1 / Java 17
├── README.md                      # ce fichier
├── RAPPORT.md                     # rapport détaillé (chaque étape expliquée)
├── src/main/java/ma/orange/poc/
│   ├── model/ServiceRequest.java        # variable de process (POJO JSON)
│   ├── events/ServiceEvent.java         # payload événement Kafka
│   └── service/
│       ├── ProvisioningService.java     # ex-ProvisioningDelegate
│       └── NotificationService.java     # ex-Success/NotifyDelegate + Kafka
├── src/main/resources/
│   ├── demandeServiceIT.bpmn2           # BPMN porté en Kogito
│   └── application.properties           # profils dev / prod / test
├── src/test/java/...DemandeServiceITTest.java
├── keycloak/realm-export.json           # realm + users + rôles + client
├── k8s/                                 # 00 ns, 10 postgres, 20 kafka,
│   └── ...                              # 30 keycloak, 40 app, 50 netpol, kustomization
├── scripts/                             # deploy-minikube / smoke-test / undeploy
└── docs/
    ├── 01-inventaire-migration.md       # EPIC 1
    ├── 02-architecture-cible.md         # EPIC 2
    ├── 03-conventions-modelisation.md   # EPIC 3
    └── mapping-camunda7-kogito.md       # mapping construction par construction
```

---

## 7. Observer les événements Kafka

```bash
kubectl -n kogito-poc exec -it deploy/kafka -- \
  /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server localhost:9092 --topic it-service-events --from-beginning
```

---

## 8. Périmètre

- **Porté et exécutable** : `DemandeServiceIT` (quick win identifié en Story 1.2).
- **Feuille de route** : `deploy-cluster` (processus complexe), documenté dans `docs/mapping-camunda7-kogito.md` — non exécutable ici.
