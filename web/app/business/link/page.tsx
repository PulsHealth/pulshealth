import { redirect } from "next/navigation";

// The free link builder lives on pulshealth.com; older links still lead here.
export const dynamic = "force-dynamic";

export default function LinkPage() {
  redirect("https://pulshealth.com/link-builder/");
}
