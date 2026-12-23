\set ON_ERROR_STOP on

REFRESH MATERIALIZED VIEW CONCURRENTLY carsharing.monthly_model_payments;

DO $$
BEGIN
    -- После замеров оба индекса должны быть на месте.
    IF to_regclass('carsharing.idx_payments_paid_at') IS NULL
       OR to_regclass('carsharing.idx_rentals_car_start') IS NULL THEN
        RAISE EXCEPTION 'После отката замеров отсутствует индекс';
    END IF;

    -- Сравниваем отчёт с исходными платежами в обоих направлениях.
    IF EXISTS (
        WITH expected AS (
            SELECT
                date_trunc('month', p.paid_at AT TIME ZONE 'Europe/Moscow')::date AS payment_month,
                m.model_id,
                m.brand,
                m.model_name,
                count(DISTINCT p.rental_id) AS paid_rentals,
                count(*) AS payment_count,
                sum(p.amount_rub) AS paid_rub
            FROM carsharing.payments AS p
            JOIN carsharing.rentals AS r USING (rental_id)
            JOIN carsharing.cars AS c USING (car_id)
            JOIN carsharing.car_models AS m USING (model_id)
            GROUP BY 1, m.model_id, m.brand, m.model_name
        )
        (
            SELECT * FROM expected
            EXCEPT
            SELECT * FROM carsharing.monthly_model_payments
        )
        UNION ALL
        (
            SELECT * FROM carsharing.monthly_model_payments
            EXCEPT
            SELECT * FROM expected
        )
    ) THEN
        RAISE EXCEPTION 'Данные отчёта не совпадают с платежами';
    END IF;
END;
$$;
