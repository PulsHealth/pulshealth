import { LocalePage, localeMetadata } from "@/components/locale-page";

export const metadata = localeMetadata("fr");

export default function Page() {
  return <LocalePage locale="fr" />;
}
