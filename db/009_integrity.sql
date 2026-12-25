-- У машины может быть только одна запись о текущем месте стоянки.
-- Завершённые стоянки остаются в истории.
CREATE UNIQUE INDEX uq_location_events_active_car
    ON carsharing.car_location_events (car_id)
    WHERE departed_at IS NULL;
