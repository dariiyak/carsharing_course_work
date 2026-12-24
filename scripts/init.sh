#!/bin/sh
set -e
for file in /sql/*.sql /access.sql; do
    psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f "$file"
done
