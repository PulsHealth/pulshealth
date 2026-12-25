import type { Metadata } from "next";

import { ConnectPhonePage, type Search } from "@/components/ConnectPhonePage";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Connect this Android phone — PulsHealth" };

export default function ConnectPage({ searchParams }: { searchParams: Search }) {
  return ConnectPhonePage({ phone: "android", searchParams });
}
