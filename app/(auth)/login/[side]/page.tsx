import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import type { Metadata } from "next";
import { getVertical } from "@/features/verticals/queries";
import { getSession, homeFor } from "@/features/auth/session";
import { signInWithGoogle } from "@/features/auth/actions";
import { SignInForm } from "@/features/auth/components/sign-in-form";
import { SignUpForm } from "@/features/auth/components/sign-up-form";
import { safeNext } from "@/features/auth/schema";
import { getCountries } from "@/features/countries/queries";
import { aNoun } from "@/lib/format";

type Props = { params: Promise<{ side: string }>; searchParams: Promise<{ tab?: string; next?: string; error?: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { side } = await params;
  return { title: side === "freelancer" ? "Freelancer sign in" : "Customer sign in" };
}

export default async function SidePage({ params, searchParams }: Props) {
  const [{ side }, sp, v, session, countries] = await Promise.all([params, searchParams, getVertical(), getSession(), getCountries()]);
  if (side !== "customer" && side !== "freelancer") notFound();
  if (session) redirect(homeFor(session.profile));

  const tab = sp.tab === "signup" ? "signup" : "signin";
  const next = safeNext(sp.next, "") || undefined;
  const q = (t: string) => `/login/${side}?tab=${t}${next ? `&next=${encodeURIComponent(next)}` : ""}`;
  const isCustomer = side === "customer";

  return (
    <div className="card-lg">
      <Link href="/login" className="back-link">← Choose a different account type</Link>
      <h1 style={{ fontSize: 28, marginBottom: 6 }}>{isCustomer ? `Hire ${aNoun(v)}` : `For ${v.noun_plural}`}</h1>
      <p className="muted" style={{ marginBottom: 22 }}>
        {isCustomer
          ? next?.startsWith("/customer/book")
            ? "Sign in or create a free account so your booking request can be sent."
            : "Sign in to manage your bookings, or create a free account."
          : `Sign in to your ${v.noun} account, or apply to join ${v.site_name}.`}
      </p>

      <div className="tabs" role="tablist">
        <Link href={q("signin")} aria-current={tab === "signin" ? "page" : undefined}>Sign in</Link>
        <Link href={q("signup")} aria-current={tab === "signup" ? "page" : undefined}>
          {isCustomer ? "Create account" : `Apply as ${aNoun(v)}`}
        </Link>
      </div>

      {isCustomer ? (
        <>
          {sp.error === "google" ? <p className="form-msg error">Google sign-in isn&apos;t available right now. Use email instead.</p> : null}
          <form action={signInWithGoogle}>
            {next ? <input type="hidden" name="next" value={next} /> : null}
            <button className="btn btn-quiet btn-block" type="submit">Continue with Google</button>
          </form>
          <div className="divider">or with email</div>
        </>
      ) : tab === "signup" ? (
        <div className="note" style={{ marginBottom: 20 }}>
          <strong>Applying takes about 10 minutes.</strong> After this step you&apos;ll add your profile, prices and
          documents. Your profile stays hidden until our team approves it, usually within two days.
        </div>
      ) : null}

      {tab === "signin" ? (
        <SignInForm side={side} next={next} submitLabel={isCustomer ? "Sign in" : `Sign in to your ${v.noun} account`} />
      ) : (
        <SignUpForm
          side={side}
          next={next}
          countries={countries}
          submitLabel={isCustomer ? "Create free account" : "Start your application"}
          cityHint={isCustomer ? "Where you usually book — you can change it per booking." : `Where you're based. You'll choose how far you travel next.`}
        />
      )}
    </div>
  );
}
