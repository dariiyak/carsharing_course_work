\getenv password API_PASSWORD
CREATE ROLE carsharing_api LOGIN PASSWORD :'password';
GRANT USAGE ON SCHEMA carsharing TO carsharing_api;
GRANT SELECT ON carsharing.car_models, carsharing.tariffs,
    carsharing.available_cars TO carsharing_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON carsharing.clients, carsharing.cars TO carsharing_api;
GRANT SELECT, INSERT, UPDATE ON carsharing.rentals TO carsharing_api;
GRANT SELECT, INSERT ON carsharing.payments TO carsharing_api;
GRANT INSERT ON carsharing.audit_log TO carsharing_api;
