import psycopg
from fastapi import HTTPException
from psycopg.rows import dict_row


def connect():
    return psycopg.connect(row_factory=dict_row, connect_timeout=5)


def require_row(cursor):
    row = cursor.fetchone()
    if row is None:
        raise HTTPException(404, "Запись не найдена")
    return row
