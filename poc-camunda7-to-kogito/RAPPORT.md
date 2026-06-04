# Rapport détaillé — Migration Camunda 7 → Kogito

**Proof of Concept** : portage du processus `DemandeServiceIT` de Camunda Platform 7 vers Apache KIE / Kogito, sur Quarkus, déployé sur Minikube, avec PostgreSQL (persistance), Kafka (événementiel) et Keycloak (sécurité OIDC).

**Contexte** : migration Camunda 7 → Kogito chez Orange Business. Le présent PoC matérialise plusieurs stories du backlog (EPIC 1/2/3) sur un processus pilote.

---

## Table des matières

1. [Objectif et démarche](#1-objectif-et-démarche)
2. [Pourquoi Kogito, et quelles versions](#2-pourquoi-kogito-et-quelles-versions)
3. [Choix du processus pilote](#3-choix-du-processus-pilote)
4. [Le portage du BPMN, expliqué](#4-le-portage-du-bpmn-expliqué)
5. [Le code applicatif](#5-le-code-applicatif)
6. [Persistance, événementiel, sécurité](#6-persistance-événementiel-sécurité)
7. [Déploiement Minikube, étape par étape](#7-déploiement-minikube-étape-par-étape)
8. [Validation et tests](#8-validation-et-tests)
9. [Couverture du backlog](#9-couverture-du-backlog)
10. [Limites et suite](#10-limites-et-suite)

---

## 1. Objectif et démarche

Camunda Platform 7 est en fin de vie communautaire. L'objectif est de prouver qu'un processus métier réel peut être porté vers **Kogito** (la génération cloud-native du moteur, alignée Quarkus/Jakarta) sans perte de fonctionnalité, tout en posant les fondations plateforme (sécurité, persistance, événementiel) attendues par le backlog.

La démarche suit les trois EPIC :

- **EPIC 1 — Discovery** : inventorier les deux BPMN fournis, scorer leur complexité, choisir un pilote, définir la coexistence.
- **EPIC 2 — Architecture** : poser le socle Kubernetes (Kogito + Postgres + Kafka + Keycloak), sécuriser, observer.
- **EPIC 3 — Factory** : transformer ce pilote en **template réutilisable** et fixer les conventions de portage.

Les analyses détaillées sont dans `docs/01`, `docs/02`, `docs/03` et `docs/mapping-camunda7-kogito.md`. Ce rapport en donne le fil conducteur et explique chaque étape d'exécution.

---

## 2. Pourquoi Kogito, et quelles versions

Kogito est l'évolution cloud-native de jBPM/Drools : le BPMN n'est plus interprété par un moteur central déployé séparément, mais **compilé en code** dans une application Quarkus autonome, qui expose automatiquement une API REST. Cela change la nature du déploiement (un microservice par domaine de process) et colle au backlog (templates, GitOps, namespaces).

**Versions retenues (vérifiées) :**

- **Kogito 10.1.0** : la génération compatible **Quarkus 3 / Jakarta EE 10**. Les anciennes lignes (1.x, 2.44-Alpha) ne supportent pas Quarkus 3 et ont été écartées.
- **Quarkus 3.15.1 LTS** : support long terme, Java 17.
- BOMs combinés : `io.quarkus.platform:quarkus-bom:3.15.1` + `org.kie.kogito:kogito-bom:10.1.0`.

---

## 3. Choix du processus pilote

Deux processus ont été fournis. Leur scoring (détaillé en `docs/01`) :

| Processus | Score complexité | Décision |
|---|---|---|
| `DemandeServiceIT` | 🟢 1.2 / 5 | **Pilote — porté et exécutable** |
| `deploy-cluster` (CaaS) | 🔴 4.3 / 5 | Feuille de route — documenté, non porté |

`DemandeServiceIT` est un **quick win** : flux linéaire, une gateway, trois Java Delegates, aucune external task, aucun timer, aucun script. Il permet de prouver toute la chaîne (BPMN compilé + user tasks + sécurité + persistance + Kafka) sans se heurter aux constructions coûteuses.

`deploy-cluster` concentre au contraire toute la difficulté (≈25 external tasks, multi-instances, timers, messages, boundary errors, Groovy). Le porter dans un PoC aurait dilué la preuve. Il est traité comme **roadmap** avec un plan de portage construction par construction (`docs/mapping-camunda7-kogito.md`).

---

## 4. Le portage du BPMN, expliqué

Le BPMN source utilise des extensions propriétaires `camunda:*`. Le BPMN cible (`src/main/resources/demandeServiceIT.bpmn2`) les remplace par du BPMN standard interprétable par Kogito.

**Service tasks.** Là où Camunda écrivait `camunda:class="com.it.workflow.ProvisioningDelegate"`, Kogito utilise un service task `implementation="Java"` qui référence un `interface`/`operation` BPMN pointant vers un **bean CDI**. Convention work-item : une entrée `Parameter`, une sortie `Result`, reliées à la variable de process `request`. Les trois delegates source deviennent :

- `ProvisioningDelegate` → `ProvisioningService.provision(request)`
- `SuccessDelegate` → `NotificationService.notifySuccess(request)`
- `NotifyDelegate` → `NotificationService.notifyRejection(request)`

**Gateway.** L'expression JUEL `${approved == true}` devient une expression Java (`approved != null && approved.booleanValue()`) sur la branche « Accepted » ; la branche « Rejected » est le flux par défaut.

**User tasks.** Le `camunda:formRef` (form embarqué) est retiré : la tâche se complète via l'API user-task générée. On ajoute les groupes `employees` (saisie) et `managers` (validation), mappés aux rôles Keycloak — ce qui relie modélisation et sécurité.

Le détail figure dans `docs/mapping-camunda7-kogito.md`, partie A.

---

## 5. Le code applicatif

Trois classes Java portent la logique métier (package `ma.orange.poc`) :

- **`ServiceRequest`** — la variable de process, un POJO sérialisé en JSON (jamais en binaire Java, conformément à la Story 3.3). Champs : `requester`, `serviceType`, `description`, `approved`, `status`, `ticketId`.
- **`ProvisioningService`** (`@ApplicationScoped`) — migration de `ProvisioningDelegate` : simule le provisioning (attribue un `ticketId`, passe le statut à `PROVISIONED`).
- **`NotificationService`** (`@ApplicationScoped`) — migration de `SuccessDelegate`/`NotifyDelegate` : journalise la notification **et publie un événement** `ServiceEvent` (JSON) sur Kafka via un `Emitter` MicroProfile Reactive Messaging (canal `service-events` → topic `it-service-events`).

C'est le passage du modèle « delegate qui manipule un contexte d'exécution » au modèle « bean CDI testable qui reçoit/retourne un objet métier ».

---

## 6. Persistance, événementiel, sécurité

**Persistance (PostgreSQL).** L'addon `kogito-addons-quarkus-persistence-jdbc` + `quarkus-jdbc-postgresql` rend les instances de process durables. `kogito.persistence.type=jdbc` et `quarkus.flyway.migrate-at-start=true` : Flyway crée le schéma technique au démarrage. Une instance survit donc à un redémarrage du pod.

**Événementiel (Kafka).** Canal sortant `service-events` (connecteur `smallrye-kafka`) vers le topic `it-service-events`. Chaque notification émet un événement métier consommable par un service d'audit ou un Data Index — base de l'historisation cible (remplaçant la History de Camunda).

**Sécurité (Keycloak / OIDC).** Quarkus OIDC en `application-type=service` protège toutes les API par Bearer token ; seuls health/metrics/openapi sont publics. Le realm `kogito` (importé depuis `keycloak/realm-export.json`) définit les rôles `employees`/`managers`, les utilisateurs de test, et le client confidentiel `kogito-app`.

> **Piège Keycloak résolu.** On force `KC_HOSTNAME=http://keycloak:8080` et `KC_HOSTNAME_STRICT=false` pour que l'**issuer** du token reste constant (`http://keycloak:8080/realms/kogito`), que l'on accède à Keycloak depuis le cluster ou via port-forward. Sans cela : 401 « invalid issuer ». C'est l'erreur classique d'une intégration OIDC en Kubernetes.

---

## 7. Déploiement Minikube, étape par étape

Le script `scripts/deploy-minikube.sh` enchaîne :

1. **Vérification/démarrage de Minikube** (avec CNI Calico pour activer les NetworkPolicies).
2. **`eval $(minikube docker-env)`** — le client Docker pointe vers le daemon **interne** de Minikube. Ainsi l'image construite est directement visible par le cluster, sans registry. C'est pourquoi le déploiement applicatif utilise `imagePullPolicy: Never`.
3. **Build du JAR** Quarkus (`mvn -DskipTests clean package`, fast-jar).
4. **Build de l'image** `poc-camunda7-to-kogito:1.0.0` (Dockerfile.jvm, UBI9 + OpenJDK 17).
5. **Application des manifestes middleware** : namespace `kogito-poc`, PostgreSQL (Secret + PVC + Deployment + Service), Kafka (KRaft mono-nœud).
6. **Import du realm Keycloak** en ConfigMap, puis déploiement Keycloak (`start-dev --import-realm`).
7. **Attente des rollouts** middleware, puis **déploiement de l'application** (`40-app.yaml`) et des **NetworkPolicies** (`50-networkpolicy.yaml`).

L'application reçoit sa configuration par variables d'environnement (profil `prod`) : `JDBC_URL`, identifiants Postgres (depuis `postgres-secret`), `KAFKA_BOOTSTRAP`, `OIDC_AUTH_SERVER_URL`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` (depuis `kogito-app-secret`). Les probes K8s s'appuient sur `/q/health/ready` et `/q/health/live`.

> **Note réseau (sandbox).** Le projet est livré prêt à compiler ; le build Maven n'a pas été exécuté ici car l'accès à Maven Central n'était pas disponible dans l'environnement de préparation. La commande de build s'exécute normalement sur un poste connecté.

---

## 8. Validation et tests

**Tests automatisés** (`src/test/java/.../DemandeServiceITTest.java`, `@QuarkusTest`) : démarrage d'instances et présence des tâches, en profil `test` (persistance en mémoire, OIDC désactivé, Kafka in-memory) — donc **sans aucune infrastructure externe**. Lancement : `mvn test`.

**Test de bout en bout** (`scripts/smoke-test.sh`) sur le cluster : ouvre les port-forward, récupère un token OIDC (direct access grant), démarre une instance, complète la tâche employé puis la tâche manager (`approved=true`), vérifie que l'instance se termine, et contrôle qu'un appel sans token renvoie 401.

Les deux branches du processus sont couvertes : `approved=true` → Provisioning + Notifier succès ; `approved=false` → Notifier refus.

---

## 9. Couverture du backlog

| Story | Élément du PoC |
|---|---|
| 1.1 Inventaire des assets | `docs/01` §1 |
| 1.2 Évaluation de complexité | `docs/01` §2 (heatmap, choix pilote) |
| 1.3 Stratégie de coexistence | `docs/01` §3 |
| 2.1 Architecture cible | `docs/02` §1 |
| 2.2 Sécurité (OIDC, Secrets, NetworkPolicies) | Keycloak + OIDC + `postgres-secret`/`kogito-app-secret` + `50-networkpolicy.yaml` |
| 2.3 Observabilité | Micrometer/Prometheus + SmallRye Health |
| 2.4 Middleware | Postgres, Kafka (KRaft ; Strimzi recommandé en prod) |
| 3.1 Conventions de modélisation | `docs/03` §1 + BPMN porté |
| 3.2 Templates de référence | **ce projet** (`docs/03` §2) |
| 3.3 Persistance & données | JSON/POJO, Flyway, Kafka audit (`docs/03` §3) |

---

## 10. Limites et suite

**Limites assumées du PoC (local, démonstratif) :**

- Kafka mono-nœud et Postgres mono-réplique (pas de HA) ; TLS interne désactivé ; secret OIDC en clair dans un Secret K8s.
- Pas de Data Index, Jobs Service, Grafana ni tracing (recommandés en production).

**Prochaines étapes :**

1. Industrialiser le socle prod : Strimzi (Kafka HA), Postgres HA + backups, Ingress TLS, External Secrets.
2. Déployer Jobs Service + Data Index, puis attaquer le portage de `deploy-cluster` selon `docs/mapping-camunda7-kogito.md` (workers Kafka, timers, corrélation, boundary errors, réécriture Groovy).
3. Brancher l'observabilité complète (Prometheus/Grafana/OpenTelemetry) et les alertes (lag Kafka, saturation DB).
