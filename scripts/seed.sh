#!/usr/bin/env bash
# Charge le snapshot du corpus juridique dans le core qui tourne (STORE=memory : à relancer après chaque
# redémarrage du core). L'entreprise fictive n'est pas injectée ici : elle passe par integration-service.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DOPPLER="${DOPPLER:-$(command -v doppler || echo "$LOCALAPPDATA/Microsoft/WinGet/Packages/Doppler.doppler_Microsoft.Winget.Source_8wekyb3d8bbwe/doppler.exe")}"

"$DOPPLER" run -p cortex-vibecodingarena2 -c dev_personal -- sh -c '
  INTERNAL_TOKEN="${INTERNAL_TOKEN:-$CORE_INTERNAL_TOKEN}"
  cd "$0/integration-service" && CORE_SERVICE_URL=http://localhost:3003 CORE_INTERNAL_TOKEN="$INTERNAL_TOKEN" \
    npx tsx src/legal/run.ts --snapshot
' "$ROOT"
