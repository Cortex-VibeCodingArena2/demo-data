# demo-data

Seule source de vérité de **Cortex Demo**, l'entreprise fictive de la démo, et scripts pour lancer toute la stack en local.

## Contenu

| Fichier | Rôle | Lu par |
|---|---|---|
| `company.json` | Nom, domaine (`cortex-demo.fr`), domaines clients et partenaires | integration-service (filtre de pertinence), `scripts/dev-stack.sh` |
| `personas.json` | Salariés : identifiant, nom, e-mail, rôle d'accès (`direction`, `finance`, `tech`, `dpo`), service, poste | authentication-service (comptes de démo), integration-service (boîtes simulées) |
| `story/{gmail,drive,calendar}.json` | Histoire commune : mails, Docs et réunions partagés (trésorerie, facturation SEPA, RGPD…) avec les rôles autorisés | integration-service (faux Google, `npm run seed:google`) |
| `mailboxes/<persona>.json` | Boîte Google de chaque salarié : mélange de travail et de vie privée, avec l'étiquette attendue (`truth`) pour évaluer le filtre | integration-service (faux Google, historique fictif, `npm run eval:mock`) |
| `scripts/dev-stack.sh` | Lance Postgres, auth, integration, core, gateway et front, tous branchés sur ce repo | — |
| `scripts/seed.sh` | Charge le corpus juridique dans le core | — |

Les personas sont référencés partout par leur identifiant (`claire`, `marc`…). Les dates sont relatives (`days_ago`, négatif = à venir) : la démo est toujours « d'actualité ».

## Le chemin des données

```
demo-data ──> integration-service (faux connecteur Google) ──> filtre de pertinence ──> Data Cleaner ──> core (/internal/ingest, base vectorielle)
          └─> authentication-service (comptes de démo, rôles)
```

L'entreprise fictive suit exactement le chemin des vraies données Google. Rien n'est injecté directement dans le core.

## Utilisation

Clone ce repo **à côté** des services, dans le même dossier parent :

```
GitHub/
  demo-data/
  authentication-service/
  integration-service/
  core-service/
  api-gateway/
  frontend/            (ou company-brain-front/)
```

Les services trouvent les données tout seuls (`../demo-data`). Sinon, définis `DEMO_DATA_DIR` avec le chemin du repo.

```bash
npm test                      # vérifie la cohérence (personas, références, boîtes mail)
bash scripts/dev-stack.sh     # toute la stack, Google simulé, http://localhost:3000
GOOGLE_DEMO=1 DEMO_PERSONA=claire bash scripts/dev-stack.sh   # vraie connexion Google + historique fictif de Claire
NO_FRONT=1 bash scripts/dev-stack.sh                          # back seulement
```

Prérequis : Node, Docker (Postgres de l'auth), et Doppler configuré (`doppler login`). Les clés Google et Mistral viennent de Doppler (projet `cortex-vibecodingarena2`, config `dev_personal`). Aucun secret n'est versionné ici : `scripts/secrets.local` est généré au premier lancement et ignoré par git.

## Modifier l'entreprise fictive

1. Modifie les JSON ici, et seulement ici.
2. Lance `npm test`.
3. Relance les tests d'integration-service (`npm test`) : plusieurs vérifient le contenu de l'histoire commune (nombre d'éléments, identifiants, mise en quarantaine du mail avec IBAN).

Pour ajouter un salarié : une entrée dans `personas.json` et, si besoin, une boîte `mailboxes/<id>.json`. Il devient un compte de démo au prochain `npm run db:seed` de l'auth.

Le front charge désormais les comptes de démo dynamiquement via `GET /api/auth/demo/accounts` (servis depuis `personas.json` par `authentication-service`), et `core-service` lit également `company.json`, `personas.json` et `story/*.json` ici.
