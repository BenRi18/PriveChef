import Link from "next/link";
import { getVertical } from "@/features/verticals/queries";
import { signOut } from "@/features/auth/actions";
import { BrandMark } from "./brand";
import { PortalNav, type NavItem } from "./portal-nav";

export async function PortalShell({
  nav, root, name, context, children,
}: { nav: NavItem[]; root: string; name: string; context?: string; children: React.ReactNode }) {
  const v = await getVertical();
  return (
    <div className="portal">
      <aside className="portal-side">
        <Link className="logo" href="/"><BrandMark name={v.site_name} /></Link>
        <div className="portal-who">
          <strong>{name}</strong>
          {context}
        </div>
        <PortalNav items={nav} root={root} />
        <div className="portal-side-foot">
          <Link href="/">View the site</Link>
          <form action={signOut}><button type="submit">Sign out</button></form>
        </div>
      </aside>
      <main className="portal-main">{children}</main>
    </div>
  );
}

export function PageHeading({ title, lede, action }: { title: string; lede?: string; action?: React.ReactNode }) {
  return (
    <header className="page-head row-between">
      <div>
        <h1>{title}</h1>
        {lede ? <p>{lede}</p> : null}
      </div>
      {action}
    </header>
  );
}
