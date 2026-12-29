import { redirect } from "next/navigation";
import { getSession, homeFor } from "@/features/auth/session";
import { signOut } from "@/features/auth/actions";

export default async function AccountStatus() {
  const s = await getSession();
  if (!s) redirect("/login");
  const { role, status } = s.profile;
  if (role !== "admin" && status !== "suspended" && status !== "rejected") redirect(homeFor(s.profile));

  const [title, body] =
    role === "admin"
      ? ["You're signed in as an admin", "Approvals, documents, problems, bookings and fees are managed in the Get Your Top admin page (getyourtop-admin.html), using this same email and password."]
      : status === "rejected"
        ? ["Your application wasn't approved", "Thanks for applying. We weren't able to approve your profile this time. Reply to our email if you'd like to know why or to apply again."]
        : ["Your account is paused", "Search and new bookings are switched off for this account. Contact us to sort it out."];

  return (
    <div className="card-lg">
      <h1 style={{ fontSize: 28, marginBottom: 8 }}>{title}</h1>
      <p className="muted" style={{ marginBottom: 22 }}>{body}</p>
      <form action={signOut}><button className="btn btn-quiet" type="submit">Sign out</button></form>
    </div>
  );
}
