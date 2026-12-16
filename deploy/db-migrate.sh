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

# MediLink's SQL Server container: the app reaches it as "sqlserver" on the network, but compose names
# the container itself e.g. medilink-sqlserver-1. Find the one running container whose name contains
# "sqlserver" (override with SQL_CONTAINER=<name> if needed).
SQL_CONTAINER="${SQL_CONTAINER:-}"
if [ -z "$SQL_CONTAINER" ]; then
  # 1st choice: the container answering to the name "sqlserver" on a Docker network (how the app finds it)
  matches=""
  for c in $(docker ps --format '{{.Names}}'); do
    if docker inspect -f '{{range .NetworkSettings.Networks}}{{join .Aliases " "}} {{end}}' "$c" | tr ' ' '\n' | grep -qx sqlserver; then
      matches="$matches$c"$'\n'
    fi
  done
  # 2nd choice: a running container whose name contains "sqlserver"
  [ -n "$matches" ] || matches="$(docker ps --format '{{.Names}}' | grep -E 'sqlserver' || true)"
  matches="$(printf '%s' "$matches" | grep . || true)"
  if [ "$(printf '%s\n' "$matches" | grep -c .)" -ne 1 ]; then
    echo "Expected exactly one SQL Server container (network name 'sqlserver'), found: ${matches:-none}. Set SQL_CONTAINER." >&2
    exit 1
  fi
  SQL_CONTAINER="$matches"
fi
echo "SQL Server container: $SQL_CONTAINER"
docker exec "$SQL_CONTAINER" test -x "$SQLCMD" || SQLCMD="/opt/mssql-tools/bin/sqlcmd"

# The container must know the sa password (MediLink's compose sets MSSQL_SA_PASSWORD). Check without printing it.
if ! docker exec "$SQL_CONTAINER" sh -c '[ -n "${MSSQL_SA_PASSWORD:-$SA_PASSWORD}" ]'; then
  echo "$SQL_CONTAINER has no MSSQL_SA_PASSWORD / SA_PASSWORD variable; cannot apply DB scripts." >&2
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
  docker cp "$file" "$SQL_CONTAINER:/tmp/$name"
  docker exec "$SQL_CONTAINER" sh -c '
    SQLCMDPASSWORD="${MSSQL_SA_PASSWORD:-$SA_PASSWORD}" "$0" -C -S localhost -U sa -d DV_OMECH_HRM -b -i "/tmp/$1"' "$SQLCMD" "$name" \
    || { docker exec -u 0 "$SQL_CONTAINER" rm -f "/tmp/$name"; echo "FAILED: $name (not marked as applied)"; exit 1; }
  docker exec -u 0 "$SQL_CONTAINER" rm -f "/tmp/$name"   # docker cp leaves the file owned by root
  echo "$name" >> "$APPLIED"
done
echo "Done. Applied list: $APPLIED"
