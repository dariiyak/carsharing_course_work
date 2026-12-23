-- В полном проекте 003 добавляет станции, обслуживание и поддержку.
DO $views$
BEGIN
    IF to_regclass('carsharing.stations') IS NOT NULL THEN
        CREATE VIEW carsharing.available_cars AS
        SELECT
            c.car_id,
            c.registration_plate,
            m.brand,
            m.model_name,
            m.powertrain,
            s.station_name,
            s.address
        FROM carsharing.cars AS c
        JOIN carsharing.car_models AS m ON m.model_id = c.model_id
        LEFT JOIN carsharing.car_location_events AS e
            ON e.car_id = c.car_id AND e.departed_at IS NULL
        LEFT JOIN carsharing.stations AS s ON s.station_id = e.station_id
        WHERE c.service_status = 'operational'
          AND NOT EXISTS (
              SELECT 1
              FROM carsharing.rentals AS r
              WHERE r.car_id = c.car_id AND r.ended_at IS NULL
          );

        CREATE VIEW carsharing.maintenance_queue AS
        SELECT
            o.maintenance_order_id,
            o.car_id,
            c.registration_plate,
            o.maintenance_type,
            o.description,
            o.opened_at,
            o.order_status,
            o.cost_rub
        FROM carsharing.maintenance_orders AS o
        JOIN carsharing.cars AS c ON c.car_id = o.car_id
        WHERE o.order_status <> 'closed'
        ORDER BY o.opened_at;

        CREATE VIEW carsharing.client_support_summary AS
        SELECT
            c.client_id,
            concat_ws(' ', c.first_name, c.last_name) AS client_name,
            count(t.ticket_id) AS ticket_count,
            count(t.ticket_id) FILTER (WHERE t.ticket_status IN ('new', 'in_progress')) AS open_ticket_count
        FROM carsharing.clients AS c
        LEFT JOIN carsharing.support_tickets AS t ON t.client_id = c.client_id
        GROUP BY c.client_id, c.first_name, c.last_name;
    ELSE
        CREATE VIEW carsharing.available_cars AS
        SELECT
            c.car_id,
            c.registration_plate,
            m.brand,
            m.model_name,
            m.powertrain
        FROM carsharing.cars AS c
        JOIN carsharing.car_models AS m ON m.model_id = c.model_id
        WHERE c.service_status = 'operational'
          AND NOT EXISTS (
              SELECT 1
              FROM carsharing.rentals AS r
              WHERE r.car_id = c.car_id AND r.ended_at IS NULL
          );
    END IF;
END;
$views$;

CREATE MATERIALIZED VIEW carsharing.monthly_model_payments AS
SELECT
    date_trunc('month', p.paid_at AT TIME ZONE 'Europe/Moscow')::date AS payment_month,
    m.model_id,
    m.brand,
    m.model_name,
    count(DISTINCT p.rental_id) AS paid_rentals,
    count(*) AS payment_count,
    sum(p.amount_rub) AS paid_rub
FROM carsharing.payments AS p
JOIN carsharing.rentals AS r ON r.rental_id = p.rental_id
JOIN carsharing.cars AS c ON c.car_id = r.car_id
JOIN carsharing.car_models AS m ON m.model_id = c.model_id
GROUP BY 1, m.model_id, m.brand, m.model_name
WITH DATA;
