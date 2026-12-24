import psycopg
from fastapi import FastAPI
from fastapi.responses import JSONResponse

from app.database import connect
from app.routes import clients, cars, rentals, reports

app = FastAPI(title="Каршеринг")
app.include_router(clients.router)
app.include_router(cars.router)
app.include_router(rentals.router)
app.include_router(reports.router)


@app.get("/health")
def health():
    with connect() as db:
        db.execute("SELECT client_id FROM carsharing.clients LIMIT 1")
    return {"status": "ok"}


@app.exception_handler(psycopg.Error)
async def database_error(request, error):
    if isinstance(error, psycopg.OperationalError):
        return JSONResponse({"detail": "База данных недоступна"}, status_code=503)

    messages = {
        "23505": (409, "Запись уже существует или аренда уже открыта"),
        "23503": (409, "Проверьте связи с другими записями"),
        "23514": (422, "Нарушено ограничение базы данных"),
        "22003": (422, "Число вне допустимого диапазона"),
        "P0001": (404, "Активная аренда или автомобиль не найдены"),
    }
    status, message = messages.get(error.sqlstate, (500, "Ошибка базы данных"))
    if error.sqlstate == "23514" and error.diag.message_primary.startswith(
        ("Пробег", "Автомобиль", "Водительское")
    ):
        message = error.diag.message_primary
    return JSONResponse({"detail": message}, status_code=status)
