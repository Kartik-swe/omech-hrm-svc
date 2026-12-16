#!/usr/bin/env bash
# Applies new SQL files from db/fixes/ to DV_OMECH_HRM, in name order, once each.
# Runs automatically in the Deploy workflow (as the deploy user), before the app restarts.
# By hand on the droplet:  bash /opt/omechhrm/app/deploy/db-migrate.sh
# The sa password never leaves the sqlserver container: sqlcmd reads it from the container's own
# MSSQL_SA_PASSWORD (or SA_PASSWORD) variable. Nothing is printed or saved.
# Applied file names are kept in /opt/omechhrm/db-applied.txt (no extra table needed).
set -euo pipefail

FIXES_DIR="/opt/omechhrm/app/db/fixes"
APPLIED="/opt/omechhrm/db-applied.txt"
SQLCMD="/opt/mssql-tools18/bin/sqlcmd"
docker exec sqlserver test -x "$SQLCMD" || SQLCMD="/opt/mssql-tools/bin/sqlcmd"

# The container must know the sa password (MediLink's compose sets MSSQL_SA_PASSWORD). Check without printing it.
if ! docker exec sqlserver sh -c '[ -n "${MSSQL_SA_PASSWORD:-$SA_PASSWORD}" ]'; then
  echo "sqlserver container has no MSSQL_SA_PASSWORD / SA_PASSWORD variable; cannot apply DB scripts." >&2
  exit 1
fi

touch "$APPLIED"
shopt -s nullglob
for file in "$FIXES_DIR"/*.sql; do
  name="$(basename "$file")"
  if grep -qxF "$name" "$APPLIED"; then
    continue
  fi
  echo "Applying $name"
  docker cp "$file" "sqlserver:/tmp/$name"
  docker exec sqlserver sh -c '
    SQLCMDPASSWORD="${MSSQL_SA_PASSWORD:-$SA_PASSWORD}" "$0" -C -S localhost -U sa -d DV_OMECH_HRM -b -i "/tmp/$1"' "$SQLCMD" "$name" \
    || { docker exec -u 0 sqlserver rm -f "/tmp/$name"; echo "FAILED: $name (not marked as applied)"; exit 1; }
  docker exec -u 0 sqlserver rm -f "/tmp/$name"   # docker cp leaves the file owned by root
  echo "$name" >> "$APPLIED"
done
echo "Done. Applied list: $APPLIED"
