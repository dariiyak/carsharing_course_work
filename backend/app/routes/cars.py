from typing import Literal

from fastapi import APIRouter, HTTPException, Query
from pydantic import BaseModel, Field

from app.database import connect, require_row

router = APIRouter(prefix="/cars", tags=["Автомобили"])
Status = Literal["operational", "maintenance", "retired"]


class Car(BaseModel, extra="forbid"):
    model_id: int
    registration_plate: str = Field(min_length=1, max_length=9)
    vin: str = Field(pattern="^[A-HJ-NPR-Z0-9]{17}$")
    odometer_km: int = Field(ge=0)


@router.get("")
def cars(brand: str = "", sort: Literal["id", "price"] = "id",
         limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0)):
    with connect() as db:
        return db.execute("""
            SELECT c.*, m.brand, m.model_name, t.rub_per_minute
            FROM carsharing.cars c
            JOIN carsharing.car_models m USING (model_id)
            JOIN carsharing.tariffs t USING (tariff_id)
            WHERE m.brand ILIKE %s
            ORDER BY CASE WHEN %s = 'price' THEN t.rub_per_minute END, car_id
            LIMIT %s OFFSET %s
        """, (f"%{brand}%", sort, limit, offset)).fetchall()


@router.get("/available")
def available():
    with connect() as db:
        return db.execute("SELECT * FROM carsharing.available_cars ORDER BY car_id").fetchall()


@router.post("", status_code=201)
def create(car: Car):
    with connect() as db:
        return db.execute("""
            INSERT INTO carsharing.cars
                (model_id, registration_plate, vin, odometer_km, service_status)
            VALUES (%(model_id)s, %(registration_plate)s, %(vin)s, %(odometer_km)s, 'operational')
            RETURNING *
        """, car.model_dump()).fetchone()


@router.patch("/{car_id}")
def change_status(car_id: int, status: Status):
    with connect() as db:
        require_row(db.execute(
            "SELECT car_id FROM carsharing.cars WHERE car_id = %s FOR UPDATE", (car_id,)
        ))
        active = db.execute("""
            SELECT 1 FROM carsharing.rentals WHERE car_id = %s AND ended_at IS NULL
        """, (car_id,)).fetchone()
        if active:
            raise HTTPException(409, "Автомобиль в аренде")
        return db.execute("""
            UPDATE carsharing.cars SET service_status = %s WHERE car_id = %s RETURNING *
        """, (status, car_id)).fetchone()


@router.delete("/{car_id}", status_code=204)
def delete(car_id: int):
    with connect() as db:
        require_row(db.execute(
            "DELETE FROM carsharing.cars WHERE car_id = %s RETURNING car_id", (car_id,)
        ))
