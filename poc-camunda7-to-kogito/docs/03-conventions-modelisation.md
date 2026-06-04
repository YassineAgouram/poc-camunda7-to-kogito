# Document 03 — Conventions de modélisation & standards (EPIC 3)

> **Migration Factory & Standards** — industrialiser la migration avec conventions, templates et composants réutilisables.

Couvre les Stories **3.1** (standards BPMN/DMN), **3.2** (templates de référence) et **3.3** (persistance & données).

---

## 1. Standards de modélisation BPMN/DMN (Story 3.1)

### 1.1 Patterns de remplacement des extensions Camunda

C'est le cœur de la migration. Tableau de correspondance des extensions `camunda:*` vers Kogito/BPMN standard :

| Extension Camunda 7 | Remplacement Kogito | Convention adoptée |
|---|---|---|
| `camunda:class="...Delegate"` | Service task `implementation="Java"` + `interface`/`operation` ciblant un **bean CDI** | 1 delegate → 1 méthode de service CDI |
| `camunda:type="external"` + `camunda:topic` | Service task (synchrone) **ou** worker Kafka (asynchrone) | Topics → canaux MicroProfile Reactive Messaging |
| `camunda:formRef` / `camunda:formData` | Form externe (front) consommant l'API user-task générée | Pas de form embarqué dans le moteur |
| Expression JUEL `${approved == true}` | Expression Java/MVEL équivalente | `language="http://www.java.com/java"` |
| `camunda:executionListener` + Groovy | Listener Java ou logique déplacée dans un service | Bannir Groovy (voir 3.3) |
| `camunda:inputOutput` | Data input/output associations (work-item `Parameter`/`Result`) | Convention I/O ci-dessous |

### 1.2 Conventions de nommage

| Élément | Convention | Exemple (ce PoC) |
|---|---|---|
| `process id` | PascalCase, stable (sert d'URL REST) | `DemandeServiceIT` |
| Service task | verbe + objet | `Provisioning`, `NotifySuccess` |
| User task | objet métier | `DemandeService`, `DemandValidation` |
| Variable process | camelCase | `request`, `approved` |
| Topic Kafka | kebab-case, préfixe domaine | `it-service-events` |
| Bean de service | `XxxService` (`@ApplicationScoped`) | `ProvisioningService` |

### 1.3 Convention d'entrées/sorties des service tasks (work-item)

Pour qu'un service task Kogito appelle une méthode `monService.maMethode(arg)` :

- L'`interface` BPMN porte le **FQCN** du bean (`name` et `implementationRef`).
- L'`operation` porte le **nom de la méthode**.
- **Une** data input nommée `Parameter` (l'argument), **une** data output nommée `Result` (la valeur de retour).
- Les data associations relient la variable process `request` ⇄ `Parameter`/`Result`.

C'est exactement le pattern utilisé dans `demandeServiceIT.bpmn2`.

### 1.4 Conventions d'erreurs et de timers (standardisées pour `deploy-cluster`)

- **Erreurs** : end/boundary error events avec un `errorCode` explicite (ex. `ERR_TERRAFORM`), gérés par un sous-processus de compensation ou un chemin de rattrapage. Bannir le `throw new RuntimeException` non typé.
- **Timers** : durées ISO-8601 (`PT15M`) confiées au **Jobs Service** ; les dates dynamiques (`${requestedDate}`) deviennent des expressions de timer Kogito.
- **Corrélation de messages** : chaque message a une clé de corrélation explicite (ex. `requestId`) plutôt qu'une corrélation implicite par instance.

### 1.5 Versionning

`process id` stable + version portée par l'artefact Maven (`1.0.0`). Une rupture de contrat = nouveau `process id` suffixé (`DemandeServiceITV2`) pour permettre la coexistence d'instances.

---

## 2. Templates Quarkus/Kogito de référence (Story 3.2)

**Ce projet *est* le template de référence.** Il instancie les briques demandées :

| Template attendu | Où le trouver dans ce projet |
|---|---|
| Template **process service** | `pom.xml` (kogito-quarkus) + `demandeServiceIT.bpmn2` |
| Template **worker event-driven** | `NotificationService` (`@Channel` + `Emitter` Kafka) |
| Template **API sécurisé** | `application.properties` (bloc OIDC) + realm Keycloak |
| Template **persistance PostgreSQL** | addon `persistence-jdbc` + `quarkus-flyway` + manifeste `10-postgres.yaml` |
| Template **observabilité** | micrometer/prometheus + smallrye-health |
| Template **DMN** | non inclus (hors périmètre) — à dériver de ce starter |

---

## 3. Stratégie de persistance et de données (Story 3.3)

| Règle | Décision |
|---|---|
| **Format des variables** | POJO Java sérialisés en **JSON** (Jackson). Voir `ServiceRequest`. **Aucune** sérialisation Java native (sécurité). |
| **Sérialisations dangereuses** | Bannies : pas de `Serializable` binaire stocké en base. JSON uniquement. |
| **Schéma technique** | Créé et versionné par **Flyway** (`migrate-at-start=true`) au premier démarrage ; tables Kogito de persistance des process instances. |
| **PII & rétention** | Le pilote ne stocke pas de PII sensible. Recommandation : marquer les champs PII, définir une purge des instances terminées. |
| **Audit / historique** | Camunda History → événements Kafka (`it-service-events`) consommables par un service d'audit / Data Index. |
| **Conventions DB/migrations** | 1 schéma par service, migrations Flyway versionnées dans le dépôt. |
