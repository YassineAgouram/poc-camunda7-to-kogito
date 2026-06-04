# Mapping des constructions Camunda 7 → Kogito

Ce document est la **référence technique de portage**. Il décrit, construction par construction, comment chaque élément Camunda 7 est traduit en Kogito — d'abord pour le pilote `DemandeServiceIT` (réalisé), puis pour le processus complexe `deploy-cluster` (feuille de route).

---

## Partie A — `DemandeServiceIT` (porté dans ce PoC)

### A.1 Service tasks (Java Delegates → beans CDI)

| Camunda 7 | Kogito |
|---|---|
| `<serviceTask camunda:class="com.it.workflow.ProvisioningDelegate">` | `<serviceTask implementation="Java">` ciblant `ProvisioningService.provision(...)` (`@ApplicationScoped`) |
| `<serviceTask camunda:class="com.it.workflow.SuccessDelegate">` | `NotificationService.notifySuccess(...)` |
| `<serviceTask camunda:class="com.it.workflow.NotifyDelegate">` | `NotificationService.notifyRejection(...)` |

**Principe.** Un `JavaDelegate` Camunda lit/écrit des variables via `DelegateExecution`. En Kogito, on passe à un **bean CDI** dont la méthode reçoit en argument la variable de process (`ServiceRequest`) et retourne la version modifiée, reliée par les data associations `Parameter`/`Result`. Les delegates `SuccessDelegate` et `NotifyDelegate` (notification) sont fusionnés dans un seul `NotificationService` avec deux méthodes, et publient en plus un **événement Kafka** — illustrant le pattern worker event-driven.

### A.2 Gateway exclusive et expressions

| Camunda 7 | Kogito |
|---|---|
| `${approved == true}` (JUEL) | `return approved != null && approved.booleanValue();` (`language="http://www.java.com/java"`) |
| `${approved == false}` | flux par défaut (`default`) de la gateway |

### A.3 User tasks et sécurité

| Camunda 7 | Kogito |
|---|---|
| `camunda:formRef="demandeServiceform"` | form supprimé du moteur ; la tâche est complétée via l'API REST user-task générée |
| (pas de groupe déclaré) | groupes ajoutés : `employees` (DemandeService) et `managers` (DemandValidation), mappés aux rôles realm Keycloak |

### A.4 API REST générée

À partir de `process id = DemandeServiceIT`, Kogito génère :

| Action | Endpoint |
|---|---|
| Démarrer une instance | `POST /DemandeServiceIT` |
| Lister les tâches | `GET /DemandeServiceIT/{id}/tasks?user=&group=` |
| Compléter une tâche | `POST /DemandeServiceIT/{id}/{taskName}/{taskId}?user=&group=` |
| État d'une instance | `GET /DemandeServiceIT/{id}` |

---

## Partie B — `deploy-cluster` (feuille de route, NON porté)

Ce processus est classé **refonte (score 4.3/5)**. Il n'est pas exécutable dans ce PoC. Voici le plan de portage construction par construction.

### B.1 External tasks → service tasks / workers Kafka

| Camunda 7 | Kogito |
|---|---|
| `camunda:type="external"` + `camunda:topic="create-inventory-group-topic"` | Soit un **service task** appelant un bean CDI synchrone, soit un **worker asynchrone** : le process publie une commande sur un canal sortant Kafka, un worker consomme et répond sur un canal entrant (corrélation). |
| ~20 topics distincts | autant de couples canaux entrant/sortant MicroProfile Reactive Messaging, ou un client REST sécurisé selon la latence. |
| `fake-topic` (tâches de simulation) | beans CDI « no-op » paramétrables pour conserver le flux. |

> Kogito **n'a pas** de moteur d'external-task / fetch-and-lock natif comme Camunda 7. C'est le principal effort de refonte : chaque topic doit être remodélisé.

### B.2 Sous-processus multi-instance

| Camunda 7 | Kogito |
|---|---|
| `multiInstanceLoopCharacteristics isSequential="true"` + `camunda:collection="igList"` + `camunda:elementVariable="igCode"` | Multi-instance BPMN standard supporté par Kogito : `loopDataInputRef` sur la collection, `inputDataItem` pour l'élément courant. Validation cas par cas (5 boucles : inventory groups, server pools, virtual servers, node templates, node pools). |

### B.3 Timers

| Camunda 7 | Kogito |
|---|---|
| `timeDuration` = `PT15M`, `PT2M`, `PT1M` | timer intermediate/boundary events Kogito, **planifiés par le Jobs Service** (à déployer — Story 2.4). |
| `timeDate` = `${requestedDate}` | timer à date dynamique : expression Kogito résolue depuis une variable process. |

### B.4 Messages et corrélation

| Camunda 7 | Kogito |
|---|---|
| `change-requested-date-message`, `cancel-request-message`, `retry-request-message` | message intermediate catch events Kogito, alimentés par des canaux Kafka entrants, **avec clé de corrélation explicite** (ex. `requestId`). |
| `eventBasedGateway` (attente message **ou** timer) | event-based gateway supportée ; chaque branche = un message ou un timer. |

### B.5 Boundary error event

| Camunda 7 | Kogito |
|---|---|
| `errorEventDefinition` (errorRef `Terraform_Error`, code `ERR`) attaché à `terraform-folder-creation` | boundary error event Kogito : le bean du sous-processus lève une `ProcessInstanceExecutionException`/erreur BPMN typée (code `ERR`), capturée pour router vers la branche de retry (event-based gateway → message `retry-request-message`). |

### B.6 Scripts Groovy & execution listeners

| Camunda 7 | Kogito |
|---|---|
| `conditionExpression language="groovy"` (`folders.size() == 0`) | réécrit en expression Java/MVEL : tester la taille de la collection `vsphereFolders`. |
| `camunda:executionListener` (Groovy : `execution.removeVariable(...)`) | logique déplacée dans un bean CDI ou un listener Java Kogito ; **Groovy banni** (Story 3.3). |

### B.7 Input/Output mappings

| Camunda 7 | Kogito |
|---|---|
| `camunda:inputOutput` (`requestStatus=PLANNED`, `revision=withoutS3`, ...) | data input associations Kogito + assignments, ou paramètres passés au bean de service. |

### B.8 Effort estimé (indicatif)

| Lot | Charge relative |
|---|---|
| Remodélisation des ~25 external tasks + workers | élevée |
| Timers + Jobs Service | moyenne |
| Messages + corrélation + event-based gateways | moyenne |
| Multi-instance (5 boucles) | faible-moyenne |
| Boundary error + retry | faible |
| Réécriture Groovy | faible |

> Recommandation : porter `deploy-cluster` **après** validation du pilote, en livrant d'abord le Jobs Service et un framework de workers Kafka réutilisable (Story 3.2).
