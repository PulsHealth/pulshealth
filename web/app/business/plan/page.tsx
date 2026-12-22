import { redirect } from "next/navigation";

// The address in emails sent before settings had pages of their own.
export default function OldPlanPage() {
  redirect("/business/settings/plan");
}
