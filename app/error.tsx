"use client";

export default function Error({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  return (
    <main className="auth-page">
      <div className="wrap-narrow">
        <div className="card-lg">
          <h1 style={{ fontSize: 26, marginBottom: 8 }}>Something went wrong</h1>
          <p className="muted" style={{ marginBottom: 6 }}>{error.message || "An unexpected error occurred."}</p>
          {error.digest ? <p className="small muted" style={{ marginBottom: 18 }}>Reference: {error.digest}</p> : null}
          <button className="btn btn-primary" onClick={reset}>Try again</button>
        </div>
      </div>
    </main>
  );
}
