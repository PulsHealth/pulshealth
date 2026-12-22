import "./business.css";

export function OrgTile({ org, size = 40 }: { org: { id: string; name: string; hasLogo: boolean }; size?: number }) {
  return org.hasLogo ? (
    // Served by this viewer from the business's own upload; nothing to optimise.
    // eslint-disable-next-line @next/next/no-img-element
    <img className="biz-tile" src={`/v1/logo/${org.id}`} alt="" width={size} height={size} />
  ) : (
    <div className="biz-tile" aria-hidden="true" style={{ width: size, height: size, fontSize: size * 0.45 }}>
      {org.name.slice(0, 1).toUpperCase()}
    </div>
  );
}
