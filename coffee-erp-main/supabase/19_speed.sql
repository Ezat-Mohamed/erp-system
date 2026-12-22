-- 19_speed.sql — فهارس (Index) عشان البحث مايلفّش على الجدول كله
-- آمن تشغّله أكتر من مرة، ومابيغيّرش أي بيانات

-- البيانات اللي بتتحمّل بالتاريخ (آخر 400 يوم) + اللي المندوب بيشوفه بتاعه بس
create index if not exists customer_payments_rep_created on public.customer_payments (rep_id, created_at desc);
create index if not exists customer_payments_created     on public.customer_payments (created_at desc);
create index if not exists cash_handovers_rep_created    on public.cash_handovers (rep_id, created_at desc);
create index if not exists cash_handovers_created        on public.cash_handovers (created_at desc);
create index if not exists sales_returns_rep_created     on public.sales_returns (rep_id, created_at desc);
create index if not exists sales_returns_created         on public.sales_returns (created_at desc);
create index if not exists invoice_edit_req_rep_created  on public.invoice_edit_requests (rep_id, created_at desc);
create index if not exists invoice_edit_req_created      on public.invoice_edit_requests (created_at desc);
create index if not exists load_requests_rep_created     on public.load_requests (rep_id, created_at desc);
create index if not exists load_requests_created         on public.load_requests (created_at desc);
create index if not exists shifts_started                on public.shifts (started_at desc);
create index if not exists wh_transfers_created          on public.wh_transfers (created_at desc);
create index if not exists day_closings_day              on public.day_closings (day desc);
create index if not exists emp_advances_emp_date         on public.emp_advances (employee_id, date desc);
create index if not exists emp_advances_date             on public.emp_advances (date desc);
create index if not exists payroll_month                 on public.payroll (month desc);
create index if not exists stock_moves_created           on public.stock_moves (created_at desc);
create index if not exists stock_moves_product           on public.stock_moves (product_id, created_at desc);

-- الربط بين الجداول (التقارير والأرصدة والصلاحيات)
create index if not exists invoice_items_product         on public.invoice_items (product_id);
create index if not exists customers_created_by          on public.customers (created_by);
create index if not exists treasury_tx_box               on public.treasury_tx (box_id, date desc);
create index if not exists treasury_tx_box_to            on public.treasury_tx (box_to) where box_to is not null;
create index if not exists treasury_tx_category          on public.treasury_tx (category_id);
create index if not exists treasury_tx_rep               on public.treasury_tx (rep_id) where rep_id is not null;
create index if not exists customer_payments_account     on public.customer_payments (account_id);
create index if not exists cash_handovers_account        on public.cash_handovers (account_id);
create index if not exists calls_invoice                 on public.calls (invoice_id) where invoice_id is not null;
create index if not exists profiles_warehouse            on public.profiles (warehouse_id);
create index if not exists batches_product               on public.batches (product_id);

-- تحديث إحصائيات الجداول عشان Postgres يختار الفهرس الصح
analyze;
