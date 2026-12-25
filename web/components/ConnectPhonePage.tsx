import { notFound, redirect } from "next/navigation";

import { AuthCard } from "@/components/AuthCard";
import { errorMessage, param } from "@/lib/accounts/messages";
import { PHONES, type Phone } from "@/lib/accounts/phones";
import { viewerMode } from "@/lib/mode";
import { currentSession } from "@/lib/viewer";

export type Search = Promise<Record<string, string | string[] | undefined>>;

/** The page the app opens to sign in and connect the phone it is on. */
export async function ConnectPhonePage({ phone, searchParams }: { phone: Phone; searchParams: Search }) {
  if (viewerMode() !== "accounts") notFound();
  const { name, page, route } = PHONES[phone];
  const session = await currentSession();
  const login = `/login?next=${encodeURIComponent(page)}`;
  if (!session) redirect(login);
  const search = await searchParams;
  if (session.demo) {
    return <AuthCard title="Connect your own account" subtitle={`The demo shows sample data. Sign in to your own account to sync this ${name}.`}>
      <a className="btn btn-primary btn-block" href={login}>Sign in to your account</a>
    </AuthCard>;
  }
  return <AuthCard title={`Connect this ${name}`} subtitle={<>Signed in as {session.email}.</>}
    error={errorMessage(param(search.error), { sync_address: "This database’s sync address has not been configured. Contact the person who runs it." })}>
    <p style={{ margin: "0 0 20px", fontSize: 14, lineHeight: 1.55 }}>
      {phone === "iphone"
        ? "Connect this iPhone to your PulsHealth database. You will return to the app to review the connection and tap Save & Apply before Health data is uploaded."
        : "You will return to the app to review the connection. No health data is sent before you confirm it there."}
    </p>
    <form method="post" action={route}>
      <input type="hidden" name="name" value={name} />
      <button type="submit" className="btn btn-primary btn-block">{`Connect this ${name}`}</button>
    </form>
    <form method="post" action="/api/auth/logout" style={{ marginTop: 16 }}>
      <input type="hidden" name="next" value={page} />
      <button type="submit" className="btn">Sign out to use a different account</button>
    </form>
  </AuthCard>;
}
