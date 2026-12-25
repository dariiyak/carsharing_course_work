\set ON_ERROR_STOP on

-- После тестов возвращаем исходные данные.
BEGIN;

DO $$
DECLARE
    test_car_id bigint;
    test_client_id bigint;
    test_rental_id bigint;
    initial_mileage integer;
    rate_at_start numeric;
    payment carsharing.payments;
    finished_twice boolean := false;
BEGIN
    -- Выбираем машину и клиента без активной аренды.
    SELECT car_id, odometer_km
    INTO test_car_id, initial_mileage
    FROM carsharing.cars
    WHERE NOT EXISTS (
        SELECT 1
        FROM carsharing.rentals
        WHERE rentals.car_id = cars.car_id AND ended_at IS NULL
    )
    LIMIT 1;

    SELECT client_id
    INTO test_client_id
    FROM carsharing.clients
    WHERE NOT EXISTS (
        SELECT 1
        FROM carsharing.rentals
        WHERE rentals.client_id = clients.client_id AND ended_at IS NULL
    )
    LIMIT 1;

    IF test_car_id IS NULL OR test_client_id IS NULL THEN
        RAISE EXCEPTION 'Для проверки нужны свободные клиент и автомобиль';
    END IF;

    -- Если операция прошла, RAISE EXCEPTION остановит тест.
    -- В каждом блоке перехватываем только ожидаемый тип ошибки.
    UPDATE carsharing.cars
    SET service_status = 'maintenance'
    WHERE car_id = test_car_id;

    BEGIN
        PERFORM carsharing.start_rental(test_client_id, test_car_id);
        RAISE EXCEPTION 'Удалось арендовать машину на ремонте';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    UPDATE carsharing.cars
    SET service_status = 'operational'
    WHERE car_id = test_car_id;

    -- Просроченные права
    UPDATE carsharing.clients
    SET license_issued = CURRENT_DATE - 1000,
        license_expires = CURRENT_DATE - 1
    WHERE client_id = test_client_id;

    BEGIN
        PERFORM carsharing.start_rental(test_client_id, test_car_id);
        RAISE EXCEPTION 'Удалось начать аренду с просроченными правами';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    UPDATE carsharing.clients
    SET license_expires = CURRENT_DATE + 1000
    WHERE client_id = test_client_id;

    -- Начальный пробег меньше текущего
    BEGIN
        INSERT INTO carsharing.rentals (client_id, car_id, started_at, start_odometer_km)
        VALUES (test_client_id, test_car_id, now(), initial_mileage - 1);

        RAISE EXCEPTION 'Удалось занизить начальный пробег';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    -- Права начнут действовать только завтра
    UPDATE carsharing.clients
    SET license_issued = CURRENT_DATE + 1
    WHERE client_id = test_client_id;

    BEGIN
        PERFORM carsharing.start_rental(test_client_id, test_car_id);
        RAISE EXCEPTION 'Удалось начать аренду до выдачи прав';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    UPDATE carsharing.clients
    SET license_issued = CURRENT_DATE - 1000
    WHERE client_id = test_client_id;

    -- Начинаем поездку и пробуем завершить её с неверным пробегом.
    test_rental_id := carsharing.start_rental(test_client_id, test_car_id);

    BEGIN
        PERFORM carsharing.finish_rental(test_rental_id, initial_mileage - 1, 'card', 'TEST-FINISH');
        RAISE EXCEPTION 'Удалось завершить аренду с меньшим пробегом';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    IF EXISTS (
        SELECT 1
        FROM carsharing.rentals
        WHERE rental_id = test_rental_id AND ended_at IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'После ошибки аренда должна остаться активной';
    END IF;

    -- Повторная аренда
    BEGIN
        PERFORM carsharing.start_rental(test_client_id, test_car_id);
        RAISE EXCEPTION 'Удалось открыть вторую активную аренду';
    EXCEPTION
        WHEN unique_violation THEN NULL;
    END;

    SELECT rub_per_minute INTO rate_at_start
    FROM carsharing.rentals WHERE rental_id = test_rental_id;
    UPDATE carsharing.tariffs t
    SET rub_per_minute = t.rub_per_minute * 2
    FROM carsharing.cars c
    JOIN carsharing.car_models m USING (model_id)
    WHERE c.car_id = test_car_id AND t.tariff_id = m.tariff_id;

    -- Завершаем поездку по первоначальному тарифу.
    SELECT * INTO payment FROM carsharing.finish_rental(
        test_rental_id, initial_mileage + 10, 'card', 'TEST-FINISH');
    IF payment.amount_rub IS DISTINCT FROM (
        SELECT ceil(extract(epoch FROM ended_at - started_at) / 60) * rate_at_start
        FROM carsharing.rentals WHERE rental_id = test_rental_id
    ) THEN
        RAISE EXCEPTION 'Стоимость аренды изменилась вместе с тарифом';
    END IF;
    BEGIN
        PERFORM carsharing.finish_rental(test_rental_id, initial_mileage + 10, 'card', 'TEST-FINISH-2');
        finished_twice := true;
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF finished_twice THEN
        RAISE EXCEPTION 'Повторное завершение удалось';
    END IF;
    IF (SELECT count(*) FROM carsharing.payments WHERE rental_id = test_rental_id) <> 1 THEN
        RAISE EXCEPTION 'Ожидался один итоговый платёж';
    END IF;

    BEGIN
        INSERT INTO carsharing.support_tickets (client_id, rental_id, topic, message)
        SELECT client_id, test_rental_id, 'rental', 'test' FROM carsharing.clients
        WHERE client_id <> test_client_id LIMIT 1;
        RAISE EXCEPTION 'Получилось связать чужую поездку';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    IF (SELECT odometer_km FROM carsharing.cars WHERE car_id = test_car_id)
       <> initial_mileage + 10 THEN
        RAISE EXCEPTION 'Пробег автомобиля не обновился';
    END IF;

    -- Изменение завершённой аренды
    BEGIN
        UPDATE carsharing.rentals
        SET start_odometer_km = initial_mileage + 1
        WHERE rental_id = test_rental_id;

        RAISE EXCEPTION 'Удалось изменить завершённую аренду';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;

    -- Проверяем журнал для обеих таблиц.
    IF NOT EXISTS (
        SELECT 1
        FROM carsharing.audit_log
        WHERE entity = 'rentals' AND new_row ->> 'rental_id' = test_rental_id::text
    ) THEN
        RAISE EXCEPTION 'В журнале нет записи об аренде';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM carsharing.audit_log
        WHERE entity = 'cars' AND new_row ->> 'car_id' = test_car_id::text
    ) THEN
        RAISE EXCEPTION 'В журнале нет записи об автомобиле';
    END IF;
END;
$$;

ROLLBACK;
