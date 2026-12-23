CREATE INDEX idx_payments_paid_at
    ON carsharing.payments (paid_at);

CREATE UNIQUE INDEX uq_monthly_model_payments
    ON carsharing.monthly_model_payments (payment_month, model_id);
