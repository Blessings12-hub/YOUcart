-- YOUcart delivers through its own appointed delivery partner only. The older provider values 'yango' and 'indrive' were never
-- used by the app; this stops any row from using them. Allowed: 'zedmarket' (own delivery by the seller or YOUcart) and 'partner' (the appointed delivery partner). (The enum values themselves stay, because Postgres cannot drop an
-- enum value safely; NOT VALID means existing rows are not re-checked, new and changed rows are.)
alter table public.deliveries
  add constraint deliveries_own_delivery_only check (provider in ('zedmarket', 'partner')) not valid;
