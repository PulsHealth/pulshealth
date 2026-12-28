import { LocalePage, localeMetadata } from "@/components/locale-page";

export const metadata = localeMetadata("es");

export default function Page() {
  return <LocalePage locale="es" />;
}
