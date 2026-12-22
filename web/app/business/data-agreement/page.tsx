import type { Metadata } from "next";

import { PublicFrame } from "@/components/business/Frame";
import { DATA_AGREEMENT, TERMS_VERSION } from "@/lib/business/terms";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Data processing agreement — PulsHealth for businesses" };

export default function DataAgreementPage() {
  return (
    <PublicFrame>
      <article className="biz-page text">
        <div>
          <h1>Data processing agreement</h1>
          <p className="biz-lead">
            Version {TERMS_VERSION}. This covers the member details PulsHealth holds for you. It is{" "}
            <a className="biz-link" href="https://commonpaper.com/standards/data-processing-agreement/">Common Paper’s agreement, version 1.1</a>, unedited, with this cover page.
          </p>
        </div>
        <div className="biz-panel flush">
          <table className="biz-table"><tbody>{DATA_AGREEMENT.map(([k, v]) => <tr key={k}><th scope="row">{k}</th><td>{v}</td></tr>)}</tbody></table>
        </div>
      </article>
    </PublicFrame>
  );
}
