#!/usr/bin/env bash
# Lance toute la stack Cortex en local, branchée sur l'entreprise fictive de ce repo (demo-data).
# Les repos des services sont clonés à côté de demo-data (même dossier parent) : Postgres (auth), auth :3001, integration :3002,
# core :3003, gateway :8080, front :3000. Logs dans scripts/logs. Ctrl+C arrête tout.
# Les secrets d'API (clé Mistral, INTERNAL_TOKEN) viennent de Doppler (config dev_personal) ;
# les secrets purement locaux sont générés une fois dans ./secrets.local (jamais commité).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# Source de vérité de l'entreprise fictive, lue par integration-service et authentication-service.
export DEMO_DATA_DIR="$(cd "$HERE/.." && pwd)"
json() { node -e "const c=require(process.argv[1]);console.log($1)" "$DEMO_DATA_DIR/company.json"; }
FRONT_DIR="${FRONT_DIR:-$( [ -d "$ROOT/frontend" ] && echo frontend || echo company-brain-front )}"
LOGS="$HERE/logs"
mkdir -p "$LOGS"
DOPPLER="${DOPPLER:-$(command -v doppler || echo "$LOCALAPPDATA/Microsoft/WinGet/Packages/Doppler.doppler_Microsoft.Winget.Source_8wekyb3d8bbwe/doppler.exe")}"
DOPPLER_ARGS=(run -p cortex-vibecodingarena2 -c dev_personal --)

# Secrets locaux (stables d'un lancement à l'autre : les clés JWKS de l'auth en dépendent).
if [ ! -f "$HERE/secrets.local" ]; then
  umask 077
  printf 'BETTER_AUTH_SECRET=%s\n' "$(node -e "console.log(require('crypto').randomBytes(32).toString('hex'))")" > "$HERE/secrets.local"
fi
set -a; . "$HERE/secrets.local"; set +a

# Postgres pour l'authentication-service.
if ! docker ps --format '{{.Names}}' | grep -qx cortex-dev-pg; then
  docker start cortex-dev-pg >/dev/null 2>&1 || docker run -d --name cortex-dev-pg -p 5433:5432 \
    -e POSTGRES_USER=cortex -e POSTGRES_PASSWORD=cortex -e POSTGRES_DB=auth pgvector/pgvector:pg17 >/dev/null
  until docker exec cortex-dev-pg pg_isready -U cortex -d auth >/dev/null 2>&1; do sleep 1; done
fi

export BETTER_AUTH_URL=http://localhost:8080 FRONTEND_URL=http://localhost:3000 JWT_AUDIENCE=cortex-api
AUTH_DB=postgres://cortex:cortex@localhost:5433/auth
PIDS=()
start() { # nom dossier commande...
  local name=$1 dir=$2; shift 2
  (cd "$ROOT/$dir" && exec "$@") > "$LOGS/$name.log" 2>&1 &
  PIDS+=($!)
  echo "$name lancé (logs/$name.log)"
}
trap 'kill "${PIDS[@]}" 2>/dev/null; exit 0' INT TERM

# Auth : migrations + comptes de démo, puis serveur avec connexion démo.
(cd "$ROOT/authentication-service" && DATABASE_URL=$AUTH_DB npx tsx src/db/migrate.ts && DATABASE_URL=$AUTH_DB npx tsx src/db/seed-demo.ts) > "$LOGS/auth-setup.log" 2>&1
start auth authentication-service env DATABASE_URL=$AUTH_DB DEMO_LOGIN=true \
  GOOGLE_CLIENT_ID="${GOOGLE_CLIENT_ID:-dev-placeholder}" GOOGLE_CLIENT_SECRET="${GOOGLE_CLIENT_SECRET:-dev-placeholder}" \
  npx tsx watch src/index.ts

# Core : RAG en mémoire, embeddings locaux, Mistral si LLM_API_KEY est dans Doppler.
start core core-service "$DOPPLER" "${DOPPLER_ARGS[@]}" sh -c   'exec env STORE=memory BETTER_AUTH_URL=http://localhost:8080 FRONTEND_URL=http://localhost:3000 JWT_AUDIENCE=cortex-api INTERNAL_TOKEN="${INTERNAL_TOKEN:-$CORE_INTERNAL_TOKEN}" npx tsx watch src/index.ts'

# Les URL locales sont forcées dans la commande : Doppler en définit d'autres.
# Integration : pousse vers le core. Par défaut Google simulé.
# GOOGLE_DEMO=1 : vraie connexion Google, historique fictif (persona DEMO_PERSONA, alexandre
# par défaut) puis synchro automatique des nouveaux éléments réels toutes les 15 s.
export DEMO_PARTNERS="$(json "c.partner_domains.join(',')")" DEMO_DOMAIN="$(json c.domain)" DEMO_COMPANY="$(json c.name)"
if [ -n "${GOOGLE_DEMO:-}" ]; then
  export GOOGLE_ENV="GOOGLE_MODE=live GOOGLE_HISTORY=mock DEMO_HISTORY_PERSONA=${DEMO_PERSONA:-alexandre} AUTO_SYNC_INTERVAL_SECONDS=15 RELEVANCE_COMPANY_DOMAINS=$DEMO_DOMAIN"
else
  export GOOGLE_ENV="GOOGLE_MODE=mock"
fi
start integration integration-service "$DOPPLER" "${DOPPLER_ARGS[@]}" sh -c   'exec env STORE=memory BETTER_AUTH_URL=http://localhost:8080 FRONTEND_URL=http://localhost:3000 JWT_AUDIENCE=cortex-api $GOOGLE_ENV RELEVANCE_COMPANY_NAME="$DEMO_COMPANY" RELEVANCE_PARTNER_DOMAINS=$DEMO_PARTNERS AUTH_SERVICE_URL=http://localhost:3001 CORE_SERVICE_URL=http://localhost:3003 npx tsx watch src/index.ts'

# Gateway : seule porte d'entrée des API.
start gateway api-gateway env AUTH_SERVICE_URL=http://localhost:3001 INTEGRATION_SERVICE_URL=http://localhost:3002 \
  CORE_SERVICE_URL=http://localhost:3003 npx tsx watch src/index.ts

# Front : connexion par comptes de démo (NO_FRONT=1 pour ne lancer que le back).
[ -n "${NO_FRONT:-}" ] || start front "$FRONT_DIR" env API_GATEWAY_URL=http://localhost:8080 NEXT_PUBLIC_AUTH_MODE=demo npx next dev -p 3000

# Corpus juridique dans le core (en mémoire) dès qu'il répond. Les données de l'entreprise fictive,
# elles, arrivent par integration-service (faux Google → filtre → cleaner → core), comme en production.
( until curl -sf http://localhost:3003/healthz >/dev/null; do sleep 1; done; bash "$HERE/seed.sh" ) > "$LOGS/seed.log" 2>&1 &

echo "Stack prête dans quelques secondes : http://localhost:3000"
wait
