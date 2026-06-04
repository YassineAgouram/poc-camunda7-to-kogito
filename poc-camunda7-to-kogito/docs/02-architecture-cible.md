# Document 02 — Architecture cible (EPIC 2)

> **Target Architecture & Platform Foundation** — socle Kubernetes, sécurité, observabilité et middleware.

Couvre les Stories **2.1** (architecture cible), **2.2** (sécurité), **2.3** (observabilité) et **2.4** (middleware).

---

## 1. Architecture cible Kogito sur Kubernetes (Story 2.1)

### 1.1 Vue d'ensemble

```
                          ┌──────────────────────────────────────────────┐
                          │            Namespace : kogito-poc              │
                          │                                                │
    Bearer token (OIDC)   │   ┌───────────────┐      ┌──────────────────┐ │
  ───────────────────────────▶│  kogito-app   │─────▶│   PostgreSQL     │ │
   (port-forward / Ingress)│   │  (Quarkus +   │ JDBC │  (persistance    │ │
                          │   │   Kogito)     │      │   des process)   │ │
                          │   │  process svc  │      └──────────────────┘ │
                          │   │  REST API     │                           │
                          │   │  /q/health    │─────▶┌──────────────────┐ │
                          │   │  /q/metrics   │ Kafka│   Kafka (KRaft)  │ │
                          │   └───────┬───────┘      │  topic:          │ │
                          │           │              │ it-service-events│ │
                          │           │ OIDC         └──────────────────┘ │
                          │           ▼                                   │
                          │   ┌───────────────┐                          │
                          │   │   Keycloak    │  realm: kogito           │
                          │   │  (OIDC IdP)   │  roles: employees,       │
                          │   └───────────────┘         managers         │
                          └──────────────────────────────────────────────┘
```

### 1.2 Services et rôles

| Service | Rôle | Choix PoC |
|---|---|---|
| **Kogito Process Service** | Exécute le BPMN `DemandeServiceIT`, expose l'API REST générée, gère les user tasks | Embarqué dans `kogito-app` (Quarkus) |
| **Decision Service (DMN)** | Évaluation de règles | Non utilisé (aucun DMN dans le périmètre) |
| **Jobs Service** | Déclenche les timers / jobs différés | Non requis pour le pilote (aucun timer). **Requis** pour `deploy-cluster` |
| **Data Index** | Indexation/recherche des instances (GraphQL) | Hors périmètre PoC ; recommandé en production |
| **Broker événementiel** | Transport des événements métier | **Kafka** (topic `it-service-events`) |
| **Persistance** | Stockage durable des instances | **PostgreSQL** + addon `persistence-jdbc` (Flyway crée le schéma) |

### 1.3 Découpage par namespaces

- PoC : namespace unique **`kogito-poc`** (simplicité).
- Production (recommandation) : séparer `kogito-apps`, `kogito-data` (Postgres/Kafka), `kogito-security` (Keycloak), avec NetworkPolicies inter-namespaces.

### 1.4 Mode de déploiement

- **Pas de dépendance à l'ancien Kogito Operator** (déprécié). On utilise des manifestes Kubernetes standard + Kustomize.
- Production : GitOps (Argo CD) + Helm/Kustomize, images poussées dans un registry. Pour le PoC, l'image est construite directement dans le daemon Docker de Minikube (`imagePullPolicy: Never`).

---

## 2. Sécurité plateforme (Story 2.2)

| Exigence | Mise en œuvre dans le PoC |
|---|---|
| **OIDC opérationnel** | Quarkus OIDC (`application-type=service`), realm Keycloak `kogito`, client confidentiel `kogito-app`. Toutes les API exigent un Bearer token ; seuls `/q/health/*`, `/q/metrics`, `/q/openapi`, `/q/swagger-ui/*` sont publics. |
| **Mapping claims → rôles** | Rôles realm `employees` et `managers` mappés aux groupes BPMN homonymes (voir `demandeServiceIT.bpmn2`). |
| **Secrets externalisés** | `Secret` Kubernetes `postgres-secret` (identifiants DB) et `kogito-app-secret` (secret client OIDC). |
| **NetworkPolicies** | `default-deny-ingress` + `allow-same-namespace` (nécessite un CNI type Calico). |
| **TLS** | Désactivé en interne pour le PoC (`tls.verification=none`). En production : Ingress/Gateway avec TLS terminé en amont, mTLS via service mesh optionnel. |
| **Rotation des secrets** | Hors PoC ; recommandation : External Secrets Operator + coffre (Vault). |

> ⚠️ **Point d'attention Keycloak (issuer).** Le déploiement fixe `KC_HOSTNAME=http://keycloak:8080` et `KC_HOSTNAME_STRICT=false` afin que l'**issuer** du token soit constant (`http://keycloak:8080/realms/kogito`), qu'on accède à Keycloak depuis l'intérieur du cluster (nom de service `keycloak`) ou via port-forward. Sans cela, l'application rejette les tokens (401 « invalid issuer »).

---

## 3. Observabilité (Story 2.3)

| Exigence | PoC |
|---|---|
| Métriques Prometheus | `quarkus-micrometer-registry-prometheus` → `/q/metrics` |
| Health checks | `quarkus-smallrye-health` → `/q/health/live` et `/q/health/ready` (utilisés par les probes K8s) |
| Dashboards Grafana | Hors PoC (recommandation : ServiceMonitor + Grafana) |
| Tracing distribué | Hors PoC (recommandation : OpenTelemetry + Jaeger/Tempo) |
| Alerting | Hors PoC (recommandation : règles sur erreurs, lag Kafka, saturation DB, Jobs Service) |

---

## 4. Middleware cible (Story 2.4)

| Composant | PoC (local) | Recommandation production |
|---|---|---|
| **PostgreSQL** | `postgres:16-alpine`, 1 réplique, PVC 1 Gi | Cluster HA (operator), backups planifiés |
| **Kafka** | `apache/kafka:3.8.0` mono-nœud (mode KRaft, sans ZooKeeper) | **Strimzi** (cluster répliqué, ce que vise la Story 2.4) |
| **Jobs Service** | Non déployé (inutile pour le pilote) | Déployé dès qu'un processus utilise des timers |
| **Data Index** | Non déployé | Déployé pour la recherche/supervision des instances |
| **Infinispan** | Non retenu (persistance = JDBC/Postgres) | Optionnel selon besoin de cache |
| **Backups / PRA-PCA** | Hors PoC | Backups DB + tests de restauration |
