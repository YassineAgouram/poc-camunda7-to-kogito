# Document 01 — Inventaire & évaluation de complexité (EPIC 1)

> **Discovery & Assessment** — inventorier l'existant Camunda 7, qualifier les écarts et préparer les lots de migration.

Ce document couvre les Stories **1.1** (inventaire des assets), **1.2** (évaluation de complexité) et **1.3** (stratégie de coexistence) du backlog, appliquées aux deux processus fournis.

---

## 1. Inventaire des assets Camunda 7 (Story 1.1)

Deux processus BPMN ont été fournis par le métier.

### 1.1 Processus `DemandeServiceIT` (fichier *DemandeServiceIT.bpmn*)

Processus de demande de service IT simple, linéaire avec une seule décision.

| Type d'asset | Élément | Détail Camunda 7 |
|---|---|---|
| Start event | `StartEvent_1` (StartService) | démarrage simple |
| User task | `DemandeService` | `camunda:formRef="demandeServiceform"` (form de déploiement) |
| User task | `DemandValidation` | sans form déclaré |
| Exclusive gateway | `Gateway_1ydcmxd` (Decision) | 2 sorties conditionnelles |
| Service task | `Provisionning` | `camunda:class="com.it.workflow.ProvisioningDelegate"` |
| Service task | `Activity_0hkai3r` (Notifier succès) | `camunda:class="com.it.workflow.SuccessDelegate"` |
| Service task | `Notify` (Notifier refus) | `camunda:class="com.it.workflow.NotifyDelegate"` |
| End event | `Event_0bxj5hy` (CloseService) | 2 flux entrants |
| Variable | `approved` | booléen, testé dans les expressions de gateway |
| Expressions | `${approved == true}` / `${approved == false}` | JUEL |

**Java Delegates identifiés (à migrer) :** `ProvisioningDelegate`, `SuccessDelegate`, `NotifyDelegate` (package `com.it.workflow`).

**Connectors / external tasks / DMN / scripts JSR-223 :** aucun.

### 1.2 Processus `deploy-cluster` (fichier *CAAS - Deploy CaaS Cluster*)

Processus d'orchestration d'infrastructure complexe (déploiement de cluster CaaS).

| Catégorie | Quantité (≈) | Spécificités Camunda 7 |
|---|---|---|
| Service tasks **external** | ~25 | `camunda:type="external"` + `camunda:topic="..."` (pattern external-task / worker) |
| Topics distincts | ~20 | `update-status-portal-topic`, `create-inventory-group-topic`, `poll-vm-status-topic`, `fake-topic`, ... |
| User tasks | 3 | `cluster-updating-with-s3`, `s3-bucket-creation`, `rancher-s3-snapshot-status`, `rancher-resilency-tests-status` (avec `camunda:formData`) |
| Sous-processus multi-instance | 5 | `isSequential="true"` + `camunda:collection` + `camunda:elementVariable` |
| Event-based gateways | 2 | attente de message/timer |
| Message catch events | 3 | `change-requested-date-message`, `cancel-request-message`, `retry-request-message` |
| Timer catch events | ~10 | `timeDuration` (PT15M, PT2M, PT1M) et `timeDate` (`${requestedDate}`) |
| Boundary event (erreur) | 1 | `errorEventDefinition` attaché à `terraform-folder-creation` |
| Conditions Groovy | 2 | `language="groovy"` (taille de collection vSphere) |
| Execution listeners | 1 | `camunda:executionListener` + script Groovy (nettoyage de variables) |
| Input/Output mappings | plusieurs | `camunda:inputOutput` |

---

## 2. Évaluation de complexité de migration (Story 1.2)

### 2.1 Grille de scoring

Chaque processus est noté de **1 (trivial)** à **5 (refonte lourde)** sur les axes suivants :

| Axe | Poids | Pourquoi c'est coûteux en Kogito |
|---|---|---|
| Java Delegates | 1 | Conversion mécanique en beans CDI |
| External tasks / topics | 3 | Pas de moteur d'external-task natif : à remodéliser en service tasks + workers Kafka |
| Multi-instance | 2 | Supporté mais nécessite validation cas par cas |
| Timers / messages / corrélation | 3 | Nécessite Jobs Service + corrélation par message, configuration non triviale |
| Boundary error events | 2 | Sémantique d'erreur à réimplémenter |
| Scripts Groovy | 3 | JSR-223 Groovy non recommandé en Kogito ; réécriture en Java/MVEL |
| Forms Camunda | 2 | Forms Camunda non portables ; à remplacer (form externe / API) |

### 2.2 Heatmap

| Processus | Delegates | External tasks | Multi-instance | Timers/Messages | Boundary err. | Scripts | Forms | **Score global** | **Classement** |
|---|:--:|:--:|:--:|:--:|:--:|:--:|:--:|:--:|---|
| `DemandeServiceIT` | 🟢 1 | 🟢 0 | 🟢 0 | 🟢 0 | 🟢 0 | 🟢 0 | 🟡 2 | **🟢 1.2 / 5** | **Quick win — PILOTE** |
| `deploy-cluster` | 🟢 1 | 🔴 5 | 🟡 3 | 🔴 5 | 🟠 4 | 🔴 5 | 🟠 4 | **🔴 4.3 / 5** | **Refonte — phase ultérieure** |

### 2.3 Décision

- **Quick win / pilote retenu : `DemandeServiceIT`.** Aligné avec la Story 1.2 (« identifier les processus candidats au pilote »). C'est l'objet du PoC livré, **exécutable de bout en bout**.
- **Blocker / refonte partielle : `deploy-cluster`.** Documenté dans [`mapping-camunda7-kogito.md`](mapping-camunda7-kogito.md) comme feuille de route, **non porté** dans ce PoC. Les external tasks devront être remodélisées en service tasks + workers Kafka, les timers confiés au Jobs Service, et les scripts Groovy réécrits.

---

## 3. Stratégie de coexistence Camunda / Kogito (Story 1.3)

| Sujet | Décision pour le PoC |
|---|---|
| Mode de coexistence | **« New instances on Kogito / old instances on Camunda »** : aucune migration d'instance en cours. Camunda 7 continue de traiter les instances déjà démarrées jusqu'à leur fin. |
| Routage des nouvelles instances | Bascule au niveau du point d'entrée (API Gateway / portail) : les nouvelles demandes appellent l'API Kogito. |
| Cutover | Par processus, en commençant par le pilote `DemandeServiceIT`. Bascule complète d'un processus uniquement lorsque le nouveau service Kogito a passé les tests. |
| Rollback | Re-router le point d'entrée vers Camunda 7 (le moteur source reste déployé pendant la phase de transition). Aucune donnée Kogito n'est réinjectée dans Camunda. |
| Fin de vie Camunda | Lorsque toutes les instances historiques sont terminées **et** que tous les processus sont basculés. |
| Critère de bascule complète | 0 instance active sur Camunda pour le processus concerné + service Kogito validé en production. |
