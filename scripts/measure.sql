-- 1. Платежи за день
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT *
FROM carsharing.payments
WHERE paid_at >= :'day'::date
  AND paid_at < :'day'::date + 1;

-- 2. Последние 20 поездок автомобиля
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT rental_id, client_id, started_at, ended_at
FROM carsharing.rentals
WHERE car_id = :car
ORDER BY started_at DESC
LIMIT 20;

-- 3. Выручка по моделям за неделю
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT
    m.model_id,
    m.brand,
    m.model_name,
    sum(p.amount_rub) AS rub
FROM carsharing.payments p
JOIN carsharing.rentals r USING (rental_id)
JOIN carsharing.cars c USING (car_id)
JOIN carsharing.car_models m USING (model_id)
WHERE p.paid_at >= :'day'::date
  AND p.paid_at < :'day'::date + 7
GROUP BY m.model_id, m.brand, m.model_name;

-- 4. Стоимость изменения индексируемого поля. После замера возвращаем даты.
SAVEPOINT write_test;
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
UPDATE carsharing.payments
SET paid_at = paid_at + interval '1 second'
WHERE payment_id IN (
    SELECT payment_id
    FROM carsharing.payments
    ORDER BY payment_id
    LIMIT 5000
);
ROLLBACK TO write_test;
RELEASE SAVEPOINT write_test;
