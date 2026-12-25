-- Проверка аренды перед добавлением или изменением записи
CREATE FUNCTION carsharing.validate_rental()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    vehicle carsharing.cars;
    issued_on date;
    expires_on date;
    rental_date date;
BEGIN
    -- Блокируем машину и клиента до конца транзакции.
    SELECT *
    INTO vehicle
    FROM carsharing.cars
    WHERE car_id = NEW.car_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Автомобиль не найден'
            USING ERRCODE = '23503', CONSTRAINT = 'fk_rentals_car';
    END IF;

    SELECT license_issued, license_expires
    INTO issued_on, expires_on
    FROM carsharing.clients
    WHERE client_id = NEW.client_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Клиент не найден'
            USING ERRCODE = '23503', CONSTRAINT = 'fk_rentals_client';
    END IF;

    IF TG_OP = 'INSERT' THEN
        IF vehicle.service_status <> 'operational' THEN
            RAISE EXCEPTION 'Автомобиль недоступен'
                USING ERRCODE = '23514', CONSTRAINT = 'rental_car_operational';
        END IF;

        SELECT t.rub_per_minute INTO NEW.rub_per_minute
        FROM carsharing.car_models m
        JOIN carsharing.tariffs t USING (tariff_id)
        WHERE m.model_id = vehicle.model_id;

        rental_date := (NEW.started_at AT TIME ZONE 'Europe/Moscow')::date;

        IF rental_date NOT BETWEEN issued_on AND expires_on THEN
            RAISE EXCEPTION 'Водительское удостоверение не действует на дату аренды'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.start_odometer_km < vehicle.odometer_km THEN
            RAISE EXCEPTION 'Пробег не может уменьшаться' USING ERRCODE = '23514';
        END IF;
    ELSE
        -- В активной аренде нельзя менять исходные данные.
        IF OLD.ended_at IS NOT NULL
           OR NEW.client_id IS DISTINCT FROM OLD.client_id
           OR NEW.car_id IS DISTINCT FROM OLD.car_id
           OR NEW.started_at IS DISTINCT FROM OLD.started_at
           OR NEW.start_odometer_km IS DISTINCT FROM OLD.start_odometer_km
           OR NEW.rub_per_minute IS DISTINCT FROM OLD.rub_per_minute THEN
            RAISE EXCEPTION 'Историю аренды менять нельзя' USING ERRCODE = '23514';
        END IF;
    END IF;

    -- Обновляем пробег при завершении поездки.
    IF NEW.ended_at IS NOT NULL THEN
        IF NEW.end_odometer_km < vehicle.odometer_km THEN
            RAISE EXCEPTION 'Пробег не может уменьшаться' USING ERRCODE = '23514';
        END IF;

        UPDATE carsharing.cars
        SET odometer_km = NEW.end_odometer_km
        WHERE car_id = NEW.car_id
          AND odometer_km IS DISTINCT FROM NEW.end_odometer_km;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER rental_rules
BEFORE INSERT OR UPDATE ON carsharing.rentals
FOR EACH ROW EXECUTE FUNCTION carsharing.validate_rental();

-- Начало аренды
CREATE FUNCTION carsharing.start_rental(p_client bigint, p_car bigint)
RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
    new_rental_id bigint;
BEGIN
    INSERT INTO carsharing.rentals (client_id, car_id, started_at, start_odometer_km)
    SELECT p_client, car_id, clock_timestamp(), odometer_km
    FROM carsharing.cars
    WHERE car_id = p_car
    FOR UPDATE
    RETURNING rental_id INTO new_rental_id;

    IF new_rental_id IS NULL THEN
        RAISE EXCEPTION 'Автомобиль не найден';
    END IF;

    RETURN new_rental_id;
END;
$$;

-- Завершение аренды
CREATE FUNCTION carsharing.finish_rental(
    p_rental bigint, p_odometer integer, p_method text, p_transaction_ref text
)
RETURNS carsharing.payments
LANGUAGE plpgsql
AS $$
DECLARE
    payment carsharing.payments;
BEGIN
    UPDATE carsharing.rentals
    SET ended_at = clock_timestamp(),
        end_odometer_km = p_odometer
    WHERE rental_id = p_rental
      AND ended_at IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Активная аренда не найдена';
    END IF;

    INSERT INTO carsharing.payments
        (rental_id, amount_rub, paid_at, payment_method, transaction_ref)
    SELECT r.rental_id,
           ceil(extract(epoch FROM r.ended_at - r.started_at) / 60)
               * coalesce(r.rub_per_minute, t.rub_per_minute),
           clock_timestamp(), p_method, p_transaction_ref
    FROM carsharing.rentals r
    JOIN carsharing.cars c USING (car_id)
    JOIN carsharing.car_models m USING (model_id)
    JOIN carsharing.tariffs t USING (tariff_id)
    WHERE r.rental_id = p_rental
    RETURNING * INTO payment;

    RETURN payment;
END;
$$;

-- Журнал изменений автомобилей и аренд
CREATE TABLE carsharing.audit_log (
    audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    actor text NOT NULL DEFAULT session_user,
    entity text NOT NULL,
    operation text NOT NULL,
    old_row jsonb,
    new_row jsonb
);

CREATE FUNCTION carsharing.audit_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO carsharing.audit_log (entity, operation, old_row, new_row)
    VALUES (
        TG_TABLE_NAME,
        TG_OP,
        CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END,
        CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END
    );

    RETURN NULL;
END;
$$;

CREATE TRIGGER audit_cars
AFTER INSERT OR UPDATE OR DELETE ON carsharing.cars
FOR EACH ROW EXECUTE FUNCTION carsharing.audit_change();

CREATE TRIGGER audit_rentals
AFTER INSERT OR UPDATE OR DELETE ON carsharing.rentals
FOR EACH ROW EXECUTE FUNCTION carsharing.audit_change();
