import Link from "next/link";

export default function NotFound() {
  return (
    <main className="auth-page">
      <div className="wrap-narrow">
        <div className="card-lg" style={{ textAlign: "center" }}>
          <h1 style={{ fontSize: 28, marginBottom: 8 }}>Page not found</h1>
          <p className="muted" style={{ marginBottom: 20 }}>The link may be old, or the profile is no longer public.</p>
          <Link href="/" className="btn btn-primary">Go to the homepage</Link>
        </div>
      </div>
    </main>
  );
}
