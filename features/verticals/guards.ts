import "server-only";
import { notFound, redirect } from "next/navigation";
import { findVertical, getVertical, siteHref } from "./queries";

/**
 * Keeps each site's pages to its own data. If something belongs to another
 * site in the family (a chef's profile opened on the entertainer site, a
 * booking made on the other site), send the visitor to the right site; if
 * that site has no domain yet, it's simply not found here.
 */
export async function ensureOnThisSite(owner: { verticalId?: string | null; slug?: string | null }, path: string) {
  const v = await getVertical();
  if ((owner.verticalId && owner.verticalId === v.id) || (owner.slug && owner.slug === v.slug)) return v;
  const other = await findVertical(owner.verticalId ? { id: owner.verticalId } : { slug: owner.slug ?? "" });
  const href = other ? siteHref(other, path) : null;
  if (href) redirect(href);
  notFound();
}
