/** Black on white in either theme, with the margin a camera needs. */
export function QrCode({ rows, className }: { rows: boolean[][]; className?: string }) {
  const path = rows
    .flatMap((row, y) => row.map((dark, x) => (dark ? `M${x} ${y}h1v1h-1z` : "")))
    .join("");
  return (
    <svg
      role="img" aria-label="QR code of the link" viewBox={`0 0 ${rows.length} ${rows.length}`}
      shapeRendering="crispEdges" className={className}
    >
      <path d={path} fill="#000" />
    </svg>
  );
}
