\set ON_ERROR_STOP on
-- Запускать один раз на отдельной базе после загрузки схемы и примеров.
BEGIN;
SET LOCAL search_path TO carsharing, public;

INSERT INTO clients (first_name, last_name, phone, email, driver_license,
                     license_issued, license_expires)
SELECT 'Тест', 'Клиент ' || n, '+7900' || lpad(n::text, 7, '0'),
       'load' || n || '@example.test', (8000000000 + n)::text,
       DATE '2020-01-01', DATE '2030-01-01'
FROM generate_series(1, 200) AS n;

INSERT INTO cars (model_id, registration_plate, vin, odometer_km, service_status)
SELECT 1 + n % 3, 'TEST' || n, 'TEST' || lpad(n::text, 13, '0'), 0, 'operational'
FROM generate_series(1, 200) AS n;

-- У каждой пары клиент-машина по одной поездке в день.
WITH trips AS (
    SELECT u.client_id, c.car_id, day_no,
           timestamptz '2025-01-01 09:00+03' + day_no * interval '1 day' AS start_time,
           10 + day_no % 30 AS minutes
    FROM generate_series(1, 200) AS n
    JOIN clients u ON u.email = 'load' || n || '@example.test'
    JOIN cars c ON c.registration_plate = 'TEST' || n
    CROSS JOIN generate_series(0, 499) AS day_no
), added AS (
    INSERT INTO rentals (client_id, car_id, started_at, ended_at,
                         start_odometer_km, end_odometer_km)
    SELECT client_id, car_id, start_time, start_time + minutes * interval '1 minute',
           day_no * 5, day_no * 5 + 5
    FROM trips
    ORDER BY car_id, day_no
    RETURNING rental_id, car_id, started_at, ended_at
)
INSERT INTO payments (rental_id, amount_rub, paid_at, payment_method, transaction_ref)
SELECT r.rental_id, t.rub_per_minute * extract(epoch FROM r.ended_at - r.started_at) / 60,
       r.ended_at, 'card', 'LOAD-' || r.rental_id
FROM added r
JOIN cars c USING (car_id)
JOIN car_models m USING (model_id)
JOIN tariffs t USING (tariff_id);

COMMIT;
