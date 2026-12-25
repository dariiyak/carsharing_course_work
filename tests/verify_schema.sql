\set ON_ERROR_STOP on

DO $$
DECLARE
    expected_table text;
BEGIN
    FOREACH expected_table IN ARRAY ARRAY[
        'clients', 'tariffs', 'car_models', 'cars', 'rentals', 'payments',
        'stations', 'car_location_events', 'maintenance_orders',
        'rental_incidents', 'support_tickets', 'audit_log'
    ] LOOP
        IF NOT EXISTS (
            SELECT 1 FROM information_schema.tables AS schema_table
            WHERE schema_table.table_schema = 'carsharing'
              AND schema_table.table_name = expected_table
              AND schema_table.table_type = 'BASE TABLE'
        ) THEN
            RAISE EXCEPTION 'Не найдена таблица %', expected_table;
        END IF;
    END LOOP;
END;
$$;

SELECT count(*) AS clients FROM carsharing.clients;
SELECT count(*) AS cars FROM carsharing.cars;
SELECT count(*) AS rentals FROM carsharing.rentals;
SELECT count(*) AS payments FROM carsharing.payments;
SELECT count(*) AS available_cars FROM carsharing.available_cars;
SELECT count(*) AS maintenance_queue FROM carsharing.maintenance_queue;

-- Защита от дублей в available_cars не мешает закрывать стоянку и переносить машину.
BEGIN;

DO $$
DECLARE
    test_car_id bigint;
    test_station_id bigint;
    start_time timestamptz := clock_timestamp();
    violated_constraint text;
BEGIN
    SELECT car.car_id
    INTO STRICT test_car_id
    FROM carsharing.available_cars AS car
    WHERE NOT EXISTS (
        SELECT 1
        FROM carsharing.car_location_events AS location
        WHERE location.car_id = car.car_id AND location.departed_at IS NULL
    )
    ORDER BY car.car_id
    LIMIT 1;

    SELECT station_id
    INTO STRICT test_station_id
    FROM carsharing.stations
    ORDER BY station_id
    LIMIT 1;

    INSERT INTO carsharing.car_location_events (car_id, station_id, arrived_at)
    VALUES (test_car_id, test_station_id, start_time);

    BEGIN
        INSERT INTO carsharing.car_location_events (car_id, station_id, arrived_at)
        VALUES (test_car_id, test_station_id, start_time + interval '1 minute');

        RAISE EXCEPTION 'Вторая открытая стоянка не отклонена';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violated_constraint = CONSTRAINT_NAME;
        IF violated_constraint IS DISTINCT FROM 'uq_location_events_active_car' THEN
            RAISE;
        END IF;
    END;

    UPDATE carsharing.car_location_events
    SET departed_at = start_time + interval '1 minute'
    WHERE car_id = test_car_id AND departed_at IS NULL;

    INSERT INTO carsharing.car_location_events (car_id, station_id, arrived_at)
    VALUES (test_car_id, test_station_id, start_time + interval '1 minute');

    IF (SELECT count(*) FROM carsharing.available_cars WHERE car_id = test_car_id) <> 1 THEN
        RAISE EXCEPTION 'Доступный автомобиль должен встречаться в списке один раз';
    END IF;
END;
$$;

ROLLBACK;
