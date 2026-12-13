import { SiteHeader } from "@/components/layout/site-header";

export default function AuthLayout({ children }: { children: React.ReactNode }) {
  return (
    <>
      <SiteHeader />
      <main className="auth-page">
        <div className="wrap-narrow">{children}</div>
      </main>
    </>
  );
}
