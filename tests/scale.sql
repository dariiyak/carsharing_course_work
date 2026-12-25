\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = carsharing, pg_temp;

DO $$
DECLARE
    vehicle bigint;
    customer bigint;
    trip bigint;
    km integer;
BEGIN
    IF (SELECT count(*) FROM clients WHERE email LIKE 'demo81%@example.test') <> 1000
       OR (SELECT count(*) FROM payments WHERE transaction_ref LIKE 'demo-81%') <> 10000
       OR (SELECT count(*) FROM maintenance_orders) < 1000
       OR (SELECT count(*) FROM rental_incidents) < 1000
       OR (SELECT count(*) FROM support_tickets) < 1000 THEN
        RAISE EXCEPTION 'Не загружен рабочий набор';
    END IF;

    IF EXISTS (
        SELECT 1 FROM payments p
        JOIN rentals r USING (rental_id)
        JOIN cars c USING (car_id)
        JOIN car_models m USING (model_id)
        JOIN tariffs t USING (tariff_id)
        WHERE p.transaction_ref LIKE 'demo-%'
          AND (p.paid_at < r.ended_at OR r.ended_at IS NULL
               OR p.amount_rub <> extract(epoch FROM r.ended_at-r.started_at)/60*t.rub_per_minute)
    ) THEN RAISE EXCEPTION 'Ошибка расчета оплаты'; END IF;

    IF EXISTS (
        SELECT 1 FROM (
            SELECT r.*, lag(ended_at) OVER w AS prev_end, lag(end_odometer_km) OVER w AS prev_km
            FROM rentals r JOIN cars c USING (car_id)
            WHERE c.vin LIKE 'TEST0000%'
            WINDOW w AS (PARTITION BY car_id ORDER BY started_at)
        ) d WHERE started_at < prev_end OR start_odometer_km <> prev_km
    ) THEN RAISE EXCEPTION 'Нарушена история поездок'; END IF;

    SELECT car_id, odometer_km INTO STRICT vehicle, km FROM cars WHERE registration_plate='810000001';
    SELECT client_id INTO STRICT customer FROM clients WHERE email='demo810000001@example.test';
    INSERT INTO rentals (car_id,client_id,started_at,start_odometer_km)
    VALUES (vehicle,customer,'2026-12-01 10:00+03',km) RETURNING rental_id INTO trip;
    IF EXISTS (SELECT FROM available_cars WHERE car_id=vehicle) THEN
        RAISE EXCEPTION 'Занятый автомобиль доступен';
    END IF;
    BEGIN
        INSERT INTO rentals (car_id,client_id,started_at,start_odometer_km)
        VALUES (vehicle,customer,'2026-12-01 10:01+03',km);
        RAISE EXCEPTION 'Допущена двойная аренда';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    INSERT INTO payments (rental_id,amount_rub,paid_at,payment_method,transaction_ref)
    SELECT r.rental_id, 10*t.rub_per_minute, r.started_at+interval '10 minutes',
        'card','scale-test-finish'
    FROM rentals r JOIN cars c USING (car_id)
    JOIN car_models m USING (model_id) JOIN tariffs t USING (tariff_id)
    WHERE r.rental_id=trip;
    UPDATE rentals SET ended_at=started_at+interval '10 minutes', end_odometer_km=km+3
    WHERE rental_id=trip;
    IF (SELECT odometer_km FROM cars WHERE car_id=vehicle) IS DISTINCT FROM km+3 THEN
        RAISE EXCEPTION 'Пробег не обновился при завершении';
    END IF;
    IF NOT EXISTS (SELECT FROM available_cars WHERE car_id=vehicle) THEN
        RAISE EXCEPTION 'Машина не вернулась в выдачу';
    END IF;
END $$;
ROLLBACK;
