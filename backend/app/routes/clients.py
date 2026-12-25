from datetime import date
from typing import Literal

from fastapi import APIRouter, Query
from pydantic import BaseModel, Field

from app.database import connect, require_row

router = APIRouter(prefix="/clients", tags=["Клиенты"])


class Client(BaseModel, extra="forbid", str_strip_whitespace=True):
    first_name: str = Field(min_length=1)
    last_name: str = Field(min_length=1)
    phone: str = Field(pattern=r"^\+7[0-9]{10}$")
    email: str = Field(min_length=1)
    driver_license: str = Field(pattern=r"^[0-9]{10}$")
    license_issued: date
    license_expires: date


def add_client(db, client):
    return db.execute("""
        INSERT INTO carsharing.clients
            (first_name, last_name, phone, email, driver_license, license_issued, license_expires)
        VALUES
            (%(first_name)s, %(last_name)s, %(phone)s, %(email)s,
             %(driver_license)s, %(license_issued)s, %(license_expires)s)
        RETURNING *
    """, client.model_dump()).fetchone()


@router.get("")
def clients(last_name: str = "", sort: Literal["name", "id"] = "id",
            limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0),
            phone: str | None = Query(None, pattern=r"^\+7[0-9]{10}$")):
    with connect() as db:
        return db.execute("""
            SELECT * FROM carsharing.clients
            WHERE last_name ILIKE %s
              AND (%s::text IS NULL OR phone = %s)
            ORDER BY CASE WHEN %s = 'name' THEN last_name END, client_id
            LIMIT %s OFFSET %s
        """, (f"%{last_name}%", phone, phone, sort, limit, offset)).fetchall()


@router.post("", status_code=201)
def create(client: Client):
    with connect() as db:
        return add_client(db, client)


@router.post("/with-rental", status_code=201)
def register_and_rent(client: Client, car_id: int):
    with connect() as db:
        row = add_client(db, client)
        rental = db.execute("""
            SELECT carsharing.start_rental(%s, %s) AS rental_id
        """, (row["client_id"], car_id)).fetchone()
        return {"client_id": row["client_id"], "rental_id": rental["rental_id"]}


@router.get("/{client_id}")
def get_client(client_id: int):
    with connect() as db:
        return require_row(db.execute(
            "SELECT * FROM carsharing.clients WHERE client_id = %s", (client_id,)
        ))


@router.put("/{client_id}")
def update(client_id: int, client: Client):
    with connect() as db:
        return require_row(db.execute("""
            UPDATE carsharing.clients
            SET first_name = %(first_name)s, last_name = %(last_name)s,
                phone = %(phone)s, email = %(email)s, driver_license = %(driver_license)s,
                license_issued = %(license_issued)s, license_expires = %(license_expires)s
            WHERE client_id = %(id)s
            RETURNING *
        """, {**client.model_dump(), "id": client_id}))


@router.delete("/{client_id}", status_code=204)
def delete(client_id: int):
    with connect() as db:
        require_row(db.execute(
            "DELETE FROM carsharing.clients WHERE client_id = %s RETURNING client_id",
            (client_id,)
        ))
