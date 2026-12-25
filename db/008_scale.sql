\set ON_ERROR_STOP on
-- На каждую машину приходится 10 поездок. Второй пакет загружается отдельно.
\if :{?load_trips}
\else
    \set load_trips 10000
\endif

BEGIN;
SET LOCAL search_path = carsharing, pg_temp;
SET LOCAL TIME ZONE 'Europe/Moscow';

CREATE TEMP TABLE batch (
    trips integer NOT NULL CHECK (trips BETWEEN 10000 AND 10000000 AND trips % 10 = 0),
    prefix text NOT NULL
) ON COMMIT DROP;
INSERT INTO batch VALUES (:'load_trips'::integer,
    CASE WHEN :'load_trips'::integer = 10000 THEN '81' ELSE '82' END);

-- Не смешиваем повторную загрузку с уже созданной историей.
DO $$
BEGIN
    IF EXISTS (SELECT FROM clients, batch WHERE email LIKE 'demo' || prefix || '%@example.test') THEN
        RAISE EXCEPTION 'Пакет уже загружен. Для повторного замера используйте новую тестовую БД.';
    END IF;
END $$;

CREATE TEMP TABLE fleet ON COMMIT DROP AS
SELECT i, prefix || lpad(i::text, 7, '0') AS tag,
       1 + i % 3 AS model_id, 5000 + i % 60000 AS km,
       timestamptz '2026-01-01 07:00+03' + (i * 13 % 24) * interval '1 day'
           + (i * 17 % 780) * interval '1 minute' AS first_trip
FROM batch CROSS JOIN LATERAL generate_series(1, trips / 10) AS g(i);

INSERT INTO clients (first_name, last_name, phone, email, driver_license, license_issued, license_expires)
SELECT (ARRAY['Иван','Мария','Илья','Анна','Олег'])[1+i%5],
       (ARRAY['Смирнов','Орлова','Попов','Петрова','Кузнецов'])[1+i%5],
       '+70'||tag, 'demo'||tag||'@example.test', '0'||tag,
       date '2018-01-01' + i%1800, date '2028-01-01' + i%1800
FROM fleet ORDER BY i;

INSERT INTO cars (model_id, registration_plate, vin, odometer_km)
SELECT model_id, tag, 'TEST0000'||tag, km FROM fleet ORDER BY i;

-- Используем фактические ключи, в том числе после пропусков в identity.
CREATE TEMP TABLE trips_data ON COMMIT DROP AS
WITH schedule AS (
    SELECT f.i, f.tag, c.car_id, u.client_id, n, f.km, t.rub_per_minute,
           f.first_trip + n * interval '31 days' AS started_at,
           5 + (f.i*7 + n*13)%86 AS minutes
    FROM fleet f
    JOIN clients u ON u.email = 'demo'||f.tag||'@example.test'
    JOIN cars c ON c.registration_plate = f.tag
    JOIN car_models m ON m.model_id = c.model_id
    JOIN tariffs t USING (tariff_id)
    CROSS JOIN generate_series(0,9) AS g(n)
), distances AS (
    SELECT *, minutes * interval '1 minute' + started_at AS ended_at,
           minutes / 2 AS distance FROM schedule
)
SELECT *, km + sum(distance) OVER (PARTITION BY i ORDER BY n) AS end_km
FROM distances;

INSERT INTO rentals (client_id, car_id, started_at, ended_at, start_odometer_km, end_odometer_km)
SELECT client_id, car_id, started_at, ended_at, end_km-distance, end_km
FROM trips_data ORDER BY i,n;

-- Пробег обновляет триггер rental_rules при каждой завершённой поездке.

CREATE TEMP TABLE history ON COMMIT DROP AS
SELECT d.*, r.rental_id FROM trips_data d JOIN rentals r USING (client_id, car_id, started_at);

INSERT INTO payments (rental_id, amount_rub, paid_at, payment_method, transaction_ref)
SELECT rental_id, minutes*rub_per_minute, ended_at + interval '1 minute',
       CASE WHEN (i+n)%4=0 THEN 'sbp' ELSE 'card' END, 'demo-'||tag||'-'||n
FROM history ORDER BY i,n;

INSERT INTO car_location_events (car_id, station_id, arrived_at, departed_at)
SELECT car_id, 1+(i+n)%3, ended_at, lead(started_at) OVER (PARTITION BY i ORDER BY n)
FROM history;

INSERT INTO maintenance_orders (car_id, opened_at, closed_at, maintenance_type, description, cost_rub, order_status)
SELECT car_id, ended_at + interval '1 day', ended_at + interval '1 day 2 hours',
       'inspection', 'Проверка тормозной системы', 800+i%700, 'closed'
FROM history WHERE n=4;

INSERT INTO rental_incidents (rental_id, reported_at, incident_type, description, fine_rub, incident_status)
SELECT rental_id, ended_at, 'damage', 'Царапина на бампере',
       CASE WHEN i%5=0 THEN 0 ELSE 1500 END,
       CASE WHEN i%5=0 THEN 'cancelled' ELSE 'resolved' END
FROM history WHERE n=i%10;

INSERT INTO support_tickets (client_id, rental_id, created_at, topic, message, ticket_status, resolved_at)
SELECT client_id, rental_id, ended_at + interval '2 minutes', 'payment', 'Прошу выслать чек',
       CASE WHEN i%10=0 THEN 'new' ELSE 'resolved' END,
       CASE WHEN i%10<>0 THEN ended_at + interval '15 minutes' END
FROM history WHERE n=9;

DO $$
BEGIN
    IF (SELECT count(*) FROM history) <> (SELECT trips FROM batch)
       OR (SELECT count(*) FROM payments p JOIN history h USING (rental_id)) <> (SELECT trips FROM batch)
    THEN RAISE EXCEPTION 'Неполная загрузка поездок или платежей';
    END IF;
END $$;
REFRESH MATERIALIZED VIEW monthly_model_payments;
COMMIT;
