#!/bin/sh
set -eu
# Запуск из корня проекта на отдельной базе с исходными данными.
case "${PGDATABASE:-}" in
    course_test_?*) ;;
    *) echo "Укажите тестовую базу course_test_... в PGDATABASE"; exit 1 ;;
esac
case "$PGDATABASE" in
    *[!a-zA-Z0-9_]*) echo "Недопустимое имя тестовой базы"; exit 1 ;;
esac
export DATABASE_URL="dbname=$PGDATABASE"

run_sql() {
    psql -X -v ON_ERROR_STOP=1 -f "$1"
}

run_sql tests/verify_schema.sql
run_sql tests/server_logic.sql
run_sql tests/scale.sql
run_sql scripts/generate.sql
if command -v python3 >/dev/null 2>&1 && python3 -V >/dev/null 2>&1; then
    python3 scripts/benchmark.py
else
    python scripts/benchmark.py
fi
run_sql tests/optimization.sql
echo "Проверки БД пройдены"
