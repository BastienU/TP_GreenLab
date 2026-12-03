# Étape 5 : la plateforme GreenLab sur AWS

Recherches sur les services AWS qui hébergent la plateforme de données de GreenLab. Le sujet ne demande pas de déploiement : ce document explique les services, leurs options et la façon dont notre pipeline local s'y transposerait.

## 1. Le cloud en bref

Le cloud met à disposition des ressources informatiques (calcul, stockage, bases de données, réseau) à la demande, par Internet, et facturées à l'usage. On ne gère plus de serveurs physiques.

| Modèle | Ce que gère le fournisseur | Exemple AWS |
|---|---|---|
| IaaS (infrastructure) | Matériel, réseau, virtualisation | Amazon EC2 : une machine virtuelle à administrer |
| PaaS (plateforme) | IaaS + système, mises à jour, sauvegardes | Amazon RDS : une base PostgreSQL prête à l'emploi |
| SaaS (logiciel) | Toute l'application | Amazon QuickSight : un outil de tableaux de bord |

**Responsabilité partagée** : AWS sécurise l'infrastructure (centres de données, matériel, hyperviseur). Le client reste responsable de ce qu'il y met : accès, configuration réseau, chiffrement, données.

**Régions et zones de disponibilité** : une région (par exemple `eu-west-3`, Paris) regroupe plusieurs zones de disponibilité (AZ), c'est-à-dire des centres de données isolés les uns des autres. Répartir une ressource sur deux AZ la protège de la panne d'un centre.

**Types de stockage** :

- Objet (Amazon S3) : fichiers de toute taille, adressés par une clé. Idéal pour les fichiers sources, les exports et les sauvegardes.
- Bloc (Amazon EBS) : un disque attaché à une machine. C'est ce qu'utilise RDS en interne.
- Fichier (Amazon EFS) : un système de fichiers partagé entre plusieurs machines.

## 2. Architecture cible

```mermaid
flowchart LR
    subgraph Sources
        IC[InfoClimat<br/>JSON HTTPS]
        WU[Weather Underground<br/>fichiers Excel]
    end

    subgraph VPC["VPC GreenLab (sous-réseaux privés)"]
        AB[Airbyte<br/>EKS ou EC2]
        RDS[(Amazon RDS<br/>PostgreSQL<br/>raw → staging → marts)]
        ECS[Tâche ECS Fargate<br/>dbt build]
    end

    S3[(S3<br/>fichiers sources,<br/>logs Airbyte)]
    ECR[ECR<br/>image dbt]
    SM[Secrets Manager<br/>mots de passe]
    EB[EventBridge Scheduler<br/>tous les jours 7 h]
    CW[CloudWatch<br/>métriques, logs, alarmes]
    SNS[SNS<br/>e-mail d'alerte]
    SG[SageMaker<br/>Data Science]

    IC --> AB
    WU --> S3 --> AB
    AB --> RDS
    EB --> ECS
    ECR --> ECS
    SM --> ECS
    SM --> AB
    ECS --> RDS
    RDS --> SG
    RDS -. métriques, logs .-> CW
    ECS -. logs .-> CW
    AB -. logs .-> CW
    CW --> SNS
```

| Composant | En local (ce projet) | Sur AWS |
|---|---|---|
| Base de données | PostgreSQL 17 dans Docker Compose | Amazon RDS for PostgreSQL |
| Ingestion | Airbyte avec `abctl` (Kubernetes local) | Airbyte sur Amazon EKS (chart Helm) ou sur une instance EC2 |
| Fichiers Weather Underground | Serveur SFTP dans Docker | Bucket S3, lu par le connecteur S3 d'Airbyte |
| Transformations | `docker compose run --rm dbt build` | Tâche ECS Fargate planifiée par EventBridge Scheduler |
| Image dbt | Construite en local | Stockée dans Amazon ECR |
| Secrets | Fichier `.env` | AWS Secrets Manager |
| Logs et supervision | Terminal, `dbt docs` | CloudWatch Logs, métriques, alarmes, tableaux de bord |

## 3. Amazon RDS

### Ce que c'est

Amazon RDS (Relational Database Service) est un service de base de données relationnelle géré. On choisit un moteur (PostgreSQL, MySQL, MariaDB, Oracle, SQL Server ou Db2), une taille d'instance et un stockage, et AWS se charge de l'installation, des correctifs, des sauvegardes, de la réplication et de la surveillance de base.

Pour GreenLab, c'est le même PostgreSQL que notre conteneur local : le projet dbt fonctionnerait sans modification, seul le profil de connexion (hôte, utilisateur, mot de passe) change.

### Ce qu'on configure

- **Classe d'instance** : processeur et mémoire. Les classes `db.t4g` (burstables) suffisent pour démarrer, les classes `db.m` ou `db.r` (mémoire) servent pour des charges plus lourdes.
- **Stockage** : SSD `gp3` en général, avec augmentation automatique de la taille quand l'espace libre baisse (*storage autoscaling*).
- **Groupe de paramètres** : l'équivalent du fichier `postgresql.conf` (mémoire, journalisation des requêtes lentes, etc.).
- **Fenêtre de maintenance** : créneau hebdomadaire où AWS applique les mises à jour mineures.

### Haute disponibilité et montée en charge

| Option | Principe | Usage pour GreenLab |
|---|---|---|
| Multi-AZ (instance) | Une copie de secours synchrone dans une autre AZ. En cas de panne, bascule automatique en une à deux minutes environ | Continuité de service pour l'équipe Data Science |
| Multi-AZ (cluster) | Deux copies de secours lisibles, bascule plus rapide | Si la disponibilité devient critique |
| Réplica en lecture | Copie asynchrone, en lecture seule | Isoler les requêtes lourdes de SageMaker du chargement Airbyte |
| Amazon Aurora PostgreSQL | Moteur compatible PostgreSQL, stockage distribué sur trois AZ | Alternative si le volume ou la charge augmente fortement |

### Sécurité

- **Réseau** : l'instance est placée dans des sous-réseaux privés d'un VPC, sans accès public. Un groupe de sécurité (pare-feu) n'ouvre le port 5432 qu'à Airbyte, aux tâches ECS et à SageMaker.
- **Chiffrement** : au repos avec une clé AWS KMS (données, sauvegardes et réplicas), et en transit avec TLS.
- **Identifiants** : RDS peut générer et faire tourner le mot de passe administrateur dans AWS Secrets Manager. L'authentification IAM permet aussi de se connecter avec un jeton temporaire plutôt qu'un mot de passe.
- **Droits** : un utilisateur PostgreSQL par usage (Airbyte écrit dans `raw`, dbt écrit dans les autres schémas, la Data Science lit `marts` uniquement).

## 4. Amazon ECS

### Ce que c'est

Amazon ECS (Elastic Container Service) exécute des conteneurs Docker sans avoir à gérer d'orchestrateur. C'est le service qui fait tourner l'image dbt sur AWS.

| Concept | Rôle |
|---|---|
| Cluster | Regroupement logique des tâches |
| Définition de tâche | La « recette » : image, processeur, mémoire, variables, secrets, rôles IAM, configuration des logs |
| Tâche | Une exécution de la définition, qui s'arrête à la fin du programme (idéal pour `dbt build`) |
| Service | Maintient en permanence un nombre de tâches (pour une application qui doit toujours tourner) |
| Fargate | Mode sans serveur : AWS fournit la machine, on paie le processeur et la mémoire à la seconde |
| EC2 | Mode où l'on gère soi-même les machines du cluster |
| Amazon ECR | Registre privé où l'on pousse l'image Docker |

### Exécuter dbt sur ECS

1. Construire l'image `docker/dbt` (projet dbt inclus) et la pousser dans ECR.
2. Créer une définition de tâche Fargate :
   - **rôle d'exécution** : permet à ECS de télécharger l'image depuis ECR, d'écrire les logs dans CloudWatch et de lire les secrets ;
   - **rôle de tâche** : les droits AWS du code lui-même (par exemple écrire la documentation dbt dans S3) ;
   - **secrets** : `POSTGRES_PASSWORD` injecté depuis Secrets Manager, jamais écrit dans la définition ;
   - **commande** : `build` (le point d'entrée de l'image est déjà `dbt`).
3. Planifier la tâche avec **EventBridge Scheduler**, la méthode recommandée par AWS. Par exemple une expression cron tous les jours à 7 h, après les synchronisations Airbyte de 6 h.
4. La tâche démarre dans les sous-réseaux privés, se connecte à RDS, lance les modèles et les 86 tests, puis s'arrête. Si un test échoue, `dbt` renvoie un code d'erreur et la tâche est marquée en échec.

Amélioration possible : orchestrer Airbyte et dbt dans un même flux (AWS Step Functions, ou un orchestrateur comme Airflow) pour lancer dbt dès la fin réelle des synchronisations, au lieu de se fier à l'horaire.

## 5. Sauvegardes de la base

| Mécanisme | Fonctionnement | Durée de conservation |
|---|---|---|
| Sauvegardes automatiques | Instantané quotidien pendant la fenêtre de sauvegarde, plus les journaux de transactions envoyés dans S3 toutes les cinq minutes | 7 jours par défaut, jusqu'à 35 jours |
| Restauration à un instant donné (PITR) | Recrée la base dans l'état d'une seconde précise de la période de conservation | Celle des sauvegardes automatiques |
| Instantanés manuels | Copie déclenchée à la demande (avant une migration, par exemple) | Jusqu'à leur suppression |
| AWS Backup | Plans de sauvegarde centralisés : fréquence, conservation, copie vers une autre région ou un autre compte, coffre verrouillé (*Vault Lock*) contre la suppression | Définie par le plan, au-delà de 35 jours possible |

Points importants :

- Une restauration crée toujours une **nouvelle instance** : il faut ensuite rediriger les applications vers elle.
- Les sauvegardes d'une instance chiffrée sont chiffrées avec la même clé KMS.
- Il faut **tester régulièrement une restauration** : une sauvegarde jamais restaurée n'est pas une sauvegarde fiable.
- Pour GreenLab, les tables `staging` à `marts` sont reconstruites par dbt depuis `raw`. L'enjeu est surtout de protéger le schéma `raw`, qui conserve l'historique chargé par Airbyte.

Proposition : sauvegardes automatiques sur 14 jours, plus un plan AWS Backup mensuel conservé un an et copié dans une seconde région.

## 6. Surveillance avec CloudWatch

Amazon CloudWatch centralise les **métriques**, les **logs**, les **alarmes** et les **tableaux de bord** de tous les services.

### Métriques et alarmes RDS

RDS envoie ses métriques à CloudWatch chaque minute, sans configuration.

| Métrique | Ce qu'elle mesure | Alarme proposée |
|---|---|---|
| `CPUUtilization` | Charge du processeur (%) | Au-dessus de 80 % pendant 15 minutes |
| `FreeStorageSpace` | Espace disque libre | Sous 10 % de la capacité |
| `FreeableMemory` | Mémoire disponible | Baisse durable |
| `DatabaseConnections` | Connexions ouvertes | Proche du maximum autorisé |
| `ReadLatency`, `WriteLatency` | Temps des lectures et écritures disque | Hausse anormale |
| `ReplicaLag` | Retard d'un réplica en lecture | Au-dessus de quelques minutes |

Une alarme publie un message dans une rubrique **Amazon SNS**, qui prévient l'équipe par e-mail ou dans un outil de messagerie.

### Aller plus loin que les métriques de base

- **Enhanced Monitoring** : métriques du système d'exploitation (processus, mémoire, disque), toutes les 1 à 60 secondes.
- **CloudWatch Database Insights** : analyse de la charge de la base, requête par requête. Ce service remplace Performance Insights, dont AWS a fixé la fin au 31 juillet 2026.
- **Export des logs PostgreSQL** vers CloudWatch Logs : erreurs, connexions, requêtes lentes (avec `log_min_duration_statement`).
- **Événements RDS** (bascule Multi-AZ, sauvegarde, maintenance) transmis par EventBridge.

### Logs et métriques des tâches dbt

- Le pilote de logs `awslogs`, déclaré dans la définition de tâche, envoie la sortie de `dbt build` dans un groupe CloudWatch Logs (par exemple `/ecs/greenlab-dbt`).
- Un **filtre de métrique** sur ce groupe compte les lignes `FAIL` ou `ERROR` et alimente une alarme.
- **Container Insights** ajoute les métriques processeur et mémoire des tâches ECS.
- Un **tableau de bord** CloudWatch réunit l'état de RDS, la durée et le résultat des derniers `dbt build`, et les erreurs Airbyte.

## 7. Ce que l'on retient pour GreenLab

| Besoin | Réponse AWS |
|---|---|
| Base PostgreSQL fiable, accessible par SageMaker | RDS for PostgreSQL, Multi-AZ, dans un VPC privé |
| Transformations quotidiennes automatiques | Image dbt dans ECR, tâche ECS Fargate planifiée par EventBridge Scheduler |
| Pas de mot de passe dans le code | Secrets Manager, rôles IAM distincts pour l'exécution et la tâche |
| Ne pas perdre de données | Sauvegardes automatiques et PITR, plan AWS Backup copié dans une autre région |
| Savoir quand quelque chose ne va pas | Métriques et alarmes CloudWatch, logs dbt et PostgreSQL, alertes SNS |
| Maîtriser les coûts | Fargate facturé à la seconde (dbt tourne quelques minutes par jour), instance RDS dimensionnée au volume réel, alertes de budget AWS Budgets |

## Sources

- [Qu'est-ce que le stockage dans le cloud ? (AWS)](https://aws.amazon.com/fr/what-is/cloud-storage/)
- [Amazon RDS for PostgreSQL](https://aws.amazon.com/rds/postgresql/)
- [RDS : conservation des sauvegardes automatiques](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.Retaining.html)
- [RDS : restauration à un instant donné](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html)
- [Amazon RDS Backup & Restore](https://aws.amazon.com/rds/features/backup/)
- [Métriques CloudWatch pour Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html)
- [Surveiller RDS avec CloudWatch](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/monitoring-cloudwatch.html)
- [CloudWatch Database Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Database-Insights.html)
- [AWS Backup : guide du développeur](https://docs.aws.amazon.com/pdfs/aws-backup/latest/devguide/AWSBackup-dg.pdf)
- [Planifier des tâches Amazon ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/scheduling_tasks.html)
- [Envoyer les logs Amazon ECS à CloudWatch](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/using_awslogs.html)
- [Rôle d'exécution des tâches ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html)
- [Secrets Manager dans les variables d'environnement ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/secrets-envvar-secrets-manager.html)
- [Airbyte : guide d'implémentation (base externe, stockage S3)](https://docs.airbyte.com/platform/enterprise-setup/implementation-guide)
