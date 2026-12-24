from fastapi import APIRouter, Query

from app.database import connect

router = APIRouter(prefix="/reports", tags=["Отчёты"])


@router.get("/revenue")
def revenue():
    with connect() as db:
        return db.execute("""
            WITH totals AS (
                SELECT date_trunc('month', p.paid_at AT TIME ZONE 'Europe/Moscow')::date AS month,
                       m.brand, m.model_name, sum(p.amount_rub) AS revenue
                FROM carsharing.payments p
                JOIN carsharing.rentals r USING (rental_id)
                JOIN carsharing.cars c USING (car_id)
                JOIN carsharing.car_models m USING (model_id)
                GROUP BY 1, 2, 3
            )
            SELECT *, dense_rank() OVER (PARTITION BY month ORDER BY revenue DESC) AS place
            FROM totals
            ORDER BY month DESC, place
        """).fetchall()


@router.get("/clients")
def activity(min_trips: int = Query(1, ge=1)):
    with connect() as db:
        return db.execute("""
            SELECT client_id, count(*) AS trips,
                   sum(end_odometer_km - start_odometer_km) AS km
            FROM carsharing.rentals
            WHERE ended_at IS NOT NULL
            GROUP BY client_id
            HAVING count(*) >= %s
            ORDER BY trips DESC, client_id
        """, (min_trips,)).fetchall()
