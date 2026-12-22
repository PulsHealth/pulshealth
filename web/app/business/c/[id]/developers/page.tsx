import { redirect } from "next/navigation";

// One key and one set of webhooks serve every collection, so they have a page of their own.
export default function OldDevelopersPage() {
  redirect("/business/developers");
}
