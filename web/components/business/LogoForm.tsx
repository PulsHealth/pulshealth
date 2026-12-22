"use client";

import { useState } from "react";

import { removeLogo, saveLogo } from "@/app/business/actions";
import { ActionButton, ActionForm } from "./client";
import { type FormValue, Preview } from "./CollectionForm";
import { OrgTile } from "./OrgTile";

/** The logo, beside an invitation that shows it before it is saved. */
export function LogoForm({ business, example, children }: { business: { id: string; name: string; hasLogo: boolean }; example: FormValue; children: React.ReactNode }) {
  const [picked, setPicked] = useState<string | null>(null);
  const pick = (file: File | undefined) => {
    if (!file) return setPicked(null);
    const reader = new FileReader();
    reader.onload = () => setPicked(String(reader.result));
    reader.readAsDataURL(file);
  };
  // eslint-disable-next-line @next/next/no-img-element
  const tile = (size: number) => (picked ? <img className="biz-tile" src={picked} alt="" width={size} height={size} /> : <OrgTile org={business} size={size} />);
  return (
    <div className="biz-cols" style={{ alignItems: "flex-start", gap: 24 }}>
      <div className="biz-stack" style={{ flex: "1 1 460px" }}>
        {children}
        <section className="biz-panel biz-stack">
          <h2>Logo</h2>
          <ActionForm action={saveLogo} submit="Save logo">
            <div className="biz-row">
              {tile(64)}
              <label className="biz-field"><span className="biz-muted" style={{ fontWeight: 400 }}>A square PNG or JPEG, up to 256 KB</span><input className="biz-input" type="file" name="logo" required accept="image/png,image/jpeg" onChange={(e) => pick(e.target.files?.[0])} /></label>
            </div>
          </ActionForm>
          {business.hasLogo && <div><ActionButton action={removeLogo} label="Remove logo" confirm="Remove it?" className="biz-btn small quiet" /></div>}
        </section>
      </div>
      <div className="biz-stack" style={{ flex: "0 1 340px" }}>
        <h2>What people see</h2>
        <Preview business={business.name} tile={tile(56)} value={example} />
      </div>
    </div>
  );
}
