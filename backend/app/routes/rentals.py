from typing import Literal

from fastapi import APIRouter
from pydantic import BaseModel, Field

from app.database import connect

router = APIRouter(prefix="/rentals", tags=["Аренда"])


class Rental(BaseModel):
    client_id: int
    car_id: int


class Finish(BaseModel, extra="forbid", str_strip_whitespace=True):
    end_odometer_km: int = Field(ge=0)
    payment_method: Literal["card", "sbp"]
    transaction_ref: str = Field(min_length=1)


@router.get("")
def history(client_id: int):
    with connect() as db:
        return db.execute("""
            SELECT * FROM carsharing.rentals
            WHERE client_id = %s
            ORDER BY started_at DESC
        """, (client_id,)).fetchall()


@router.post("", status_code=201)
def start(rental: Rental):
    with connect() as db:
        return db.execute("""
            SELECT carsharing.start_rental(%s, %s) AS rental_id
        """, (rental.client_id, rental.car_id)).fetchone()


@router.post("/{rental_id}/finish")
def finish(rental_id: int, data: Finish):
    with connect() as db:
        return db.execute("""
            SELECT * FROM carsharing.finish_rental(%s, %s, %s, %s)
        """, (rental_id, data.end_odometer_km, data.payment_method,
              data.transaction_ref)).fetchone()
