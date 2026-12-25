\set ON_ERROR_STOP on
-- Запуск из корня проекта: python3 scripts/benchmark.py
-- Используется отдельная тестовая база с уже загруженными данными.
BEGIN;
SET LOCAL TIME ZONE 'UTC';
SET LOCAL lock_timeout = '5s';

-- Берём дату и машину из существующих записей.
SELECT paid_at::date AS day
FROM carsharing.payments
ORDER BY paid_at
OFFSET (SELECT count(*) / 2 FROM carsharing.payments)
LIMIT 1
\gset

SELECT car_id AS car
FROM carsharing.rentals
GROUP BY car_id
ORDER BY count(*) DESC, car_id
LIMIT 1
\gset

ANALYZE carsharing.payments;
ANALYZE carsharing.rentals;

SAVEPOINT original_indexes;
DROP INDEX carsharing.idx_payments_paid_at;
DROP INDEX carsharing.idx_rentals_car_start;
\ir measure.sql
\ir measure.sql
\ir measure.sql

-- Возвращаем оба индекса и повторяем те же запросы.
ROLLBACK TO original_indexes;
\ir measure.sql
\ir measure.sql
\ir measure.sql
ROLLBACK;

REFRESH MATERIALIZED VIEW CONCURRENTLY carsharing.monthly_model_payments;
