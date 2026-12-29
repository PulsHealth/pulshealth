import { LocalePage, localeMetadata } from "@/components/locale-page";

export const metadata = localeMetadata("zh");

export default function Page() {
  return <LocalePage locale="zh" />;
}
