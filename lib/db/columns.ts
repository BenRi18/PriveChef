// Explicit column lists. The database hides some columns (arrival code,
// address, payment-provider ids) with column-level grants, so `select("*")`
// on these tables is refused. Always select with these lists instead.

export const BOOKING_COLUMNS =
  "id,reference,vertical_id,customer_id,freelancer_id,service_id,event_date,start_time,quantity,country_code,city," +
  "requirements,notes,status,freelancer_name,customer_name,service_title,unit_price_cents,price_unit,currency,needs_travel," +
  "travel_cost_cents,created_at,responded_at,cancelled_at,cancel_reason,cancelled_by_role,completed_at,respond_by,accepted_at," +
  "pay_by,confirmed_at,subtotal_cents,commission_bps,customer_fee_bps,customer_fee_cents,commission_cents,total_cents," +
  "freelancer_cents,card_saved_at,charge_on,charge_retry_by,release_hours,full_refund_days,partial_refund_pct,no_refund_hours," +
  "arrival_attempts,arrived_at,customer_confirmed_at,release_after,released_at,travel_release,travel_proof_path";

export const FREELANCER_COLUMNS =
  "profile_id,vertical_id,headline,bio,photo_path,base_country,base_city,travel_scope,languages,years_experience," +
  "whatsapp,onboarding_step,jobs_completed,payouts_enabled";

export const CUSTOMER_COLUMNS = "profile_id,marketing_opt_in";

export const PAYMENT_COLUMNS = "id,booking_id,provider,amount_cents,currency,status,created_at,succeeded_at";
export const REFUND_COLUMNS = "id,booking_id,amount_cents,currency,reason,status,created_at,processed_at";
export const PAYOUT_COLUMNS = "id,booking_id,freelancer_id,kind,amount_cents,currency,status,created_at,processed_at";
