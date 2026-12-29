import { RequestPage } from "@/components/request-page";

/** Where the QR code of a request leads: the same page, but iOS does not open it in PulsHealth. */
export { metadata } from "../page";

export default function Page() {
  return <RequestPage scanned />;
}
