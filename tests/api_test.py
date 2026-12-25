import os
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from threading import Barrier

from fastapi.testclient import TestClient

from app.main import app

if not os.environ.get("PGDATABASE", "").startswith("course_test_"):
    raise SystemExit("Используйте отдельную базу course_test_... с исходными данными")

api = TestClient(app)
client = {
    "first_name": "Ирина",
    "last_name": "Тестова",
    "phone": "+79001234567",
    "email": "irina@example.test",
    "driver_license": "8900123456",
    "license_issued": "2023-01-01",
    "license_expires": "2033-01-01",
}


def check_clients():
    result = api.post("/clients", json=client)
    assert result.status_code == 201, result.text
    path = "/clients/" + str(result.json()["client_id"])
    assert api.get(path).json()["phone"] == client["phone"]
    assert api.get("/clients", params={"phone": client["phone"]}).json() == [result.json()]
    assert len(api.get("/clients", params={"limit": 2}).json()) == 2
    by_name = api.get("/clients", params={"sort": "name", "limit": 2}).json()
    assert len(by_name) == 2
    assert by_name[0]["last_name"] <= by_name[1]["last_name"]
    assert api.get("/clients", params={"phone": client["phone"], "offset": 1}).json() == []
    assert api.get("/clients", params={"phone": "+70000000000"}).json() == []
    assert api.get("/clients", params={"phone": "900123"}).status_code == 422
    updated = api.put(path, json={**client, "first_name": "Нина"})
    assert updated.json()["first_name"] == "Нина"
    assert api.delete(path).status_code == 204
    assert api.get(path).status_code == 404


def check_rentals():
    barrier = Barrier(2)

    def start(client_id):
        barrier.wait(timeout=5)
        return api.post("/rentals", json={"client_id": client_id, "car_id": 1})

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(start, [1, 2]))
    assert sorted(r.status_code for r in results) == [201, 409], [r.text for r in results]
    rental_id = next(r.json()["rental_id"] for r in results if r.status_code == 201)

    # Машина занята, поэтому новый клиент не должен сохраниться.
    response = api.post("/clients/with-rental?car_id=1", json=client)
    assert response.status_code == 409, response.text
    assert api.get("/clients", params={"phone": client["phone"]}).json() == []

    # Номер платежа уже существует. Пробег и аренда должны остаться прежними.
    path = f"/rentals/{rental_id}/finish"
    payment = {"end_odometer_km": 12040, "payment_method": "card", "transaction_ref": "DEMO-0001"}
    assert api.post(path, json=payment).status_code == 409
    assert api.get("/cars?limit=1").json()[0]["odometer_km"] == 12030

    def finish(reference):
        barrier.wait(timeout=5)
        return api.post(path, json={**payment, "transaction_ref": reference})

    with ThreadPoolExecutor(max_workers=2) as pool:
        finished = list(pool.map(finish, ["CHECK-1", "CHECK-2"]))
    assert sorted(r.status_code for r in finished) == [200, 404], [r.text for r in finished]
    result = next(r for r in finished if r.status_code == 200)
    assert Decimal(str(result.json()["amount_rub"])) == Decimal("8.50")
    assert api.get("/cars?limit=1").json()[0]["odometer_km"] == 12040


if __name__ == "__main__":
    check_clients()
    check_rentals()
    for path in ["/health", "/cars/available", "/reports/revenue", "/reports/clients",
                 "/rentals?client_id=1", "/openapi.json"]:
        assert api.get(path).status_code == 200, path
    print("Проверки API пройдены")
