/** Regenerate the Watch Workout Pro sharing card with system-supplied Arial fonts. */
import { ImageResponse } from "next/og";
import { readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";

const phone = await readFile(new URL("../public/watch-workout-pro/workout-library.jpg", import.meta.url));
const fontDir = process.env.SOCIAL_CARD_FONT_DIR ?? "/System/Library/Fonts/Supplemental";
const fonts = [
  { name: "Arial", data: await readFile(join(fontDir, "Arial.ttf")), weight: 400 as const, style: "normal" as const },
  { name: "Arial", data: await readFile(join(fontDir, "Arial Bold.ttf")), weight: 700 as const, style: "normal" as const },
];

const card = new ImageResponse(<div style={{ width: "100%", height: "100%", display: "flex", justifyContent: "space-between", background: "#ddecfb", color: "#19344d", fontFamily: "Arial", padding: "0 100px 0 80px", overflow: "hidden" }}>
  <div style={{ display: "flex", flexDirection: "column", justifyContent: "center", width: 660 }}>
    <span style={{ fontSize: 34, fontWeight: 700 }}>Watch Workout Pro</span>
    <span style={{ marginTop: 24, fontSize: 76, fontWeight: 700, letterSpacing: -3, lineHeight: 1.05 }}>Custom workouts for your Apple Watch</span>
  </div>
  {/* eslint-disable-next-line @next/next/no-img-element -- ImageResponse embeds the screenshot in a PNG. */}
  <img src={`data:image/jpeg;base64,${phone.toString("base64")}`} width={300} height={653} alt="" style={{ marginTop: 70, border: "8px solid #252729", borderRadius: 44 }} />
</div>, { width: 1200, height: 630, fonts });

await writeFile(new URL("../public/watch-workout-pro/social-card.png", import.meta.url), Buffer.from(await card.arrayBuffer()));
