import { LocalePage, localeMetadata } from "@/components/locale-page";

export const metadata = localeMetadata("de");

export default function Page() {
  return <LocalePage locale="de" />;
}
