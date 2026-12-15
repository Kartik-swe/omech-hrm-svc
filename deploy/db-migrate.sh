#!/usr/bin/env bash
# Applies new SQL files from db/fixes/ to DV_OMECH_HRM, in name order, once each.
# Run on the droplet as root after a deploy that added a fix:  bash /opt/omechhrm/app/deploy/db-migrate.sh
# Uses sa from MediLink's .env only inside the sqlserver container; nothing is printed or saved.
# Applied file names are kept in /opt/omechhrm/db-applied.txt (no extra table needed).
set -euo pipefail

FIXES_DIR="/opt/omechhrm/app/db/fixes"
APPLIED="/opt/omechhrm/db-applied.txt"
SA_PASSWORD="$(grep -E '^SA_PASSWORD=' /opt/medilink/.env | cut -d= -f2-)"
SQLCMD="/opt/mssql-tools18/bin/sqlcmd"
docker exec sqlserver test -x "$SQLCMD" || SQLCMD="/opt/mssql-tools/bin/sqlcmd"

touch "$APPLIED"
shopt -s nullglob
for file in "$FIXES_DIR"/*.sql; do
  name="$(basename "$file")"
  if grep -qxF "$name" "$APPLIED"; then
    continue
  fi
  echo "Applying $name"
  docker cp "$file" "sqlserver:/tmp/$name"
  docker exec -e SQLCMDPASSWORD="$SA_PASSWORD" sqlserver "$SQLCMD" -C -S localhost -U sa -d DV_OMECH_HRM -b -i "/tmp/$name"
  docker exec sqlserver rm -f "/tmp/$name"
  echo "$name" >> "$APPLIED"
done
echo "Done. Applied list: $APPLIED"
