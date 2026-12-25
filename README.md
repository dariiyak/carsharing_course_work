# Каршеринг

Учебный проект на PostgreSQL 17 и FastAPI. API работает с клиентами, машинами, арендами и платежами.

## Запуск

Из корня проекта:

```sh
export POSTGRES_PASSWORD="$(openssl rand -hex 16)"
export API_PASSWORD="$(openssl rand -hex 16)"
docker compose -p carsharing up --build -d
```

Сохраните пароли вне репозитория и используйте их при следующих запусках.

Swagger: http://127.0.0.1:8000/docs
Проверка БД: http://127.0.0.1:8000/health

Остановка (данные сохранятся):

```sh
docker compose -p carsharing down
```

## Демонстрация

На чистой базе в Swagger:

1. GET /clients: найти клиента по номеру +79990000001.
2. GET /cars/available: найти машину № 1.
3. POST /rentals: {"client_id": 1, "car_id": 1}. Сохранить rental_id.
4. Попробовать арендовать ту же машину с client_id 2. Получим 409.
5. POST /clients/with-rental?car_id=1: отправить данные нового клиента с уникальным номером телефона. Получим 409. GET /clients с этим номером вернёт пустой список.
6. POST /rentals/{rental_id}/finish: {"end_odometer_km": 12040, "payment_method": "card", "transaction_ref": "DEMO-0001"}. Номер платежа занят. Получим 409, аренда не завершится.
7. Повторить с transaction_ref README-1. Аренда завершится, платёж сохранится.
8. GET /reports/revenue и GET /reports/clients: отчёты.

## Проверки

На отдельном чистом экземпляре PostgreSQL 17, где ещё нет роли carsharing_api. Укажите PGHOST, PGPORT, PGUSER и PGPASSWORD для пользователя с правом создавать базы и роли.

```sh
export PGDATABASE=course_test_demo
export API_PASSWORD="$(openssl rand -hex 16)"
createdb "$PGDATABASE"
for file in db/*.sql; do
  psql -X -v ON_ERROR_STOP=1 -f "$file" || exit 1
done
psql -X -v ON_ERROR_STOP=1 -f scripts/access.sql || exit 1
createdb -T "$PGDATABASE" course_test_api
sh scripts/check.sh
```

check.sh проверяет схему и бизнес-правила. Добавляет 100 000 поездок для замеров. Результаты замеров находятся в docs/results/. Для повтора нужна новая база.

API-тест на второй базе:

```sh
python3 -m venv "$HOME/.venvs/carsharing"
. "$HOME/.venvs/carsharing/bin/activate"
pip install -r backend/requirements.txt
PGDATABASE=course_test_api PGUSER=carsharing_api PGPASSWORD="$API_PASSWORD" \
  PYTHONPATH=backend python3 tests/api_test.py
```

Тест проверяет клиентов, параллельные аренды, завершение и откат операций.

## Файлы

- db/: SQL-скрипты и данные.
- backend/app/: API и подключение к БД.
- scripts/: загрузка, права и замеры.
- tests/: тесты БД и API.
- docs/: ER-модель и результаты замеров.
