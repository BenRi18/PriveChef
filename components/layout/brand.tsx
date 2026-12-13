/** "Privé Chef" → two-tone logo: "Privé" in ocean, "Chef" in ink. */
export function BrandMark({ name }: { name: string }) {
  const i = name.indexOf(" ");
  if (i < 0) return <>{name}</>;
  return (
    <>
      {name.slice(0, i)} <span>{name.slice(i + 1)}</span>
    </>
  );
}
