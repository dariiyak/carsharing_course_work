-- Небольшой набор данных для новых таблиц.

INSERT INTO carsharing.stations (station_id, station_name, address) VALUES
    (1, 'Центр', 'ул. Мясницкая, 10'),
    (2, 'Север', 'ул. Хачатуряна, 15'),
    (3, 'Запад', 'Кутузовский проспект, 30');

INSERT INTO carsharing.car_location_events (car_id, station_id, arrived_at, departed_at) VALUES
    (1, 1, '2026-09-30 20:00+03', '2026-10-01 09:00+03'),
    (2, 2, '2026-10-02 09:20+03', '2026-10-02 10:00+03'),
    (4, 3, '2026-10-14 16:30+03', NULL),
    (5, 2, '2026-10-10 18:00+03', NULL),
    (6, 1, '2026-10-14 18:30+03', '2026-10-14 19:00+03');

INSERT INTO carsharing.maintenance_orders
    (maintenance_order_id, car_id, opened_at, closed_at, maintenance_type, description, cost_rub, order_status)
VALUES
    (1, 5, '2026-10-05 10:00+03', NULL, 'repair', 'Проверить тормозную систему', 0, 'in_progress'),
    (2, 11, '2026-10-08 11:00+03', '2026-10-09 16:00+03', 'inspection', 'Плановый осмотр после пробега', 4200, 'closed'),
    (3, 12, '2026-10-12 09:30+03', NULL, 'scheduled', 'Замена расходных материалов', 0, 'open');

INSERT INTO carsharing.rental_incidents
    (incident_id, rental_id, reported_at, incident_type, description, fine_rub, incident_status)
VALUES
    (1, 2, '2026-10-02 11:00+03', 'late_return', 'Возврат автомобиля позже расчётного времени', 300, 'resolved'),
    (2, 42, '2026-10-01 00:20+03', 'damage', 'Небольшая царапина на переднем бампере', 0, 'open');

INSERT INTO carsharing.support_tickets
    (ticket_id, client_id, rental_id, created_at, topic, message, ticket_status, resolved_at)
VALUES
    (1, 2, 2, '2026-10-02 11:10+03', 'payment', 'Платёж отображается дважды', 'resolved', '2026-10-02 13:00+03'),
    (2, 6, 42, '2026-10-01 08:15+03', 'vehicle', 'Нужно уточнить состояние автомобиля', 'in_progress', NULL),
    (3, 4, 4, '2026-10-14 18:10+03', 'rental', 'Не получается завершить поездку', 'new', NULL);

ALTER TABLE carsharing.stations ALTER COLUMN station_id RESTART WITH 4;
ALTER TABLE carsharing.car_location_events ALTER COLUMN location_event_id RESTART WITH 6;
ALTER TABLE carsharing.maintenance_orders ALTER COLUMN maintenance_order_id RESTART WITH 4;
ALTER TABLE carsharing.rental_incidents ALTER COLUMN incident_id RESTART WITH 3;
ALTER TABLE carsharing.support_tickets ALTER COLUMN ticket_id RESTART WITH 4;
