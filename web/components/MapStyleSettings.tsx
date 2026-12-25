"use client";

import { RouteMap } from "./RouteMap";
import { useClientPref } from "@/lib/clientPref";
import { MAP_STYLES, mapStylePref, writeMapStyle, type MapStyleId } from "@/lib/mapStyles";
import samplePath from "@/lib/samplePath.json";
import type { RoutePoint } from "@/lib/types";

// Constant for the life of the module: the preview never changes, and a
// stable reference keeps RouteMap from rebuilding its map on every render.
const SAMPLE_ROUTE: RoutePoint[] = samplePath.map(([lat, lon], i) => ({ t: i * 30_000, lat, lon, altitude: null, speed: null }));

export function MapStyleSettings() {
  // No local copy of the selection: writeMapStyle notifies every subscriber,
  // so the preview below and any open map re-render from the same source.
  const selected = useClientPref(mapStylePref);

  function choose(id: MapStyleId) {
    writeMapStyle(id); // persists + notifies the preview / any open map
  }

  return (
    <>
      <div className="panel rise" style={{ padding: 14, marginBottom: 18 }}>
        <RouteMap route={SAMPLE_ROUTE} color="#30d158" height={260} />
        <p style={{ margin: "12px 4px 2px", fontSize: 12, color: "var(--faint)" }}>
          Live preview · map tiles are fetched from the selected provider when you view a route.
        </p>
      </div>

      <div
        className="rise"
        style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(180px, 1fr))", gap: 12, animationDelay: "40ms" }}
      >
        {MAP_STYLES.map((s) => {
          const active = selected === s.id;
          return (
            <button
              key={s.id}
              type="button"
              aria-pressed={active}
              onClick={() => choose(s.id)}
              className="panel panel-tight"
              data-active={active}
              style={{
                display: "flex",
                gap: 12,
                alignItems: "flex-start",
                textAlign: "left",
                padding: 12,
                cursor: "pointer",
                background: "transparent",
                border: `1px solid ${active ? "var(--accent)" : "var(--border)"}`,
                borderRadius: 12,
                outline: active ? "1px solid var(--accent)" : "none",
              }}
            >
              <span
                aria-hidden
                style={{
                  width: 34,
                  height: 34,
                  borderRadius: 9,
                  flex: "none",
                  background: s.swatch,
                  border: "1px solid var(--border)",
                  boxShadow: active ? "0 0 0 2px var(--accent) inset" : "none",
                }}
              />
              <span style={{ minWidth: 0 }}>
                <span style={{ display: "flex", alignItems: "center", gap: 7, fontWeight: 550 }}>
                  {s.label}
                  {active && <span className="dot" style={{ background: "var(--accent)" }} />}
                </span>
                <span style={{ display: "block", fontSize: 12, color: "var(--faint)", marginTop: 3, lineHeight: 1.4 }}>
                  {s.description}
                </span>
              </span>
            </button>
          );
        })}
      </div>
    </>
  );
}
