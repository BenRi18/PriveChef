import type { Metadata } from "next";
import { getVertical } from "@/features/verticals/queries";
import { aNoun } from "@/lib/format";

export const metadata: Metadata = { title: "FAQs" };

export default async function Faqs() {
  const v = await getVertical();
  const qa: [string, string][] = [
    [`How do I book ${aNoun(v)}?`, `Find someone you like and send a request with your date and location — it's free. They reply within ${v.respond_hours} hours with the full price, including any travel. You then have ${v.pay_hours} hours to pay, and the booking is confirmed.`],
    [`Can I book ${aNoun(v)} from another country?`, `Yes. Many ${v.noun_plural} travel nationally or internationally. They add the travel cost when they confirm, so you see the total before you pay.`],
    ["Is my money safe?", `Your payment is held by our payment provider, not passed to the ${v.noun}. It's released ${v.release_hours} hours after your booking, and only if nothing has been reported.`],
    ["What's the arrival code?", `Once you've paid, your booking page shows a 4-digit code. Give it to your ${v.noun} when they arrive. It confirms they turned up.`],
    [`What if the ${v.noun} doesn't turn up?`, `Report it from your booking page. If no arrival code was entered, you're refunded in full straight away.`],
    ["Can I cancel?", `Yes. ${v.full_refund_days}+ days before: everything back, fees included. Between ${v.no_refund_hours} hours and ${v.full_refund_days} days: ${v.partial_refund_pct}% of the ${v.noun}'s price back. Under ${v.no_refund_hours} hours: no refund, as your ${v.noun} has kept the date for you.`],
    ["Why is my card only saved?", `For bookings more than ${v.charge_window_days} days away we save your card and charge it ${v.charge_window_days} days before. Payment providers can only hold money for a limited time.`],
    [`I'm ${aNoun(v)} — how do I join?`, `Apply from the sign-in page. It takes about ten minutes: your profile, where you work, your prices and your documents. We review applications within two working days.`],
  ];
  return (
    <div className="wrap" style={{ padding: "56px 24px 40px", maxWidth: 760 }}>
      <h1 style={{ marginBottom: 24 }}>Questions, answered</h1>
      {qa.map(([q, a]) => (
        <details key={q} className="card" style={{ marginBottom: 12 }}>
          <summary style={{ fontWeight: 600, cursor: "pointer" }}>{q}</summary>
          <p className="muted" style={{ marginTop: 10 }}>{a}</p>
        </details>
      ))}
    </div>
  );
}
