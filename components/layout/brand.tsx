/**
 * The family wordmark: "Get Your Top" + the site's noun on a saffron tag.
 * "Get Your Top Chef" → Get Your Top [Chef]. Splits at the last space, so a
 * site name without spaces just shows as-is.
 */
export function BrandMark({ name }: { name: string }) {
  const i = name.lastIndexOf(" ");
  if (i < 0) return <>{name}</>;
  return (
    <>
      <span className="logo-lead">{name.slice(0, i)}</span>
      <span className="logo-tag">{name.slice(i + 1)}</span>
    </>
  );
}
