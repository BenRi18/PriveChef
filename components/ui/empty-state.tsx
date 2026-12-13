import Link from "next/link";

export function EmptyState({ title, body, href, cta }: { title: string; body: string; href?: string; cta?: string }) {
  return (
    <div className="empty">
      <h3>{title}</h3>
      <p>{body}</p>
      {href && cta ? <Link href={href} className="btn btn-primary">{cta}</Link> : null}
    </div>
  );
}
