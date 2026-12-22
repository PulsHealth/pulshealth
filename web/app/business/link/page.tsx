import type { Metadata } from "next";

import { PublicFrame } from "@/components/business/Frame";
import { LinkBuilder } from "@/components/business/LinkBuilder";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Build a free link — PulsHealth for businesses" };

export default function LinkPage() {
  return (
    <PublicFrame>
      <div className="biz-page">
        <div>
          <h1>Build a free link</h1>
          <p className="biz-lead">Make one link for each person. Their iPhone then sends to your server.</p>
        </div>
        <LinkBuilder />
      </div>
    </PublicFrame>
  );
}
