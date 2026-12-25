"use client";

import { useActionState } from "react";

import { connectIphone, type ConnectState } from "@/app/account/actions";
import { PHONES } from "@/lib/accounts/phones";

/** `any`: on a computer, for someone who has an Android phone. */
export type PhoneChoice = "iphone" | "android" | "any";

const WORDS: Record<PhoneChoice, {
  connect: string; here: string; hereSteps: string; elsewhere: string; apply: string; install: string; again: string; name: string; example: string;
}> = {
  iphone: {
    connect: "Connect an iPhone to get its pairing link and QR code. In the app, tap Save & Apply to start syncing.",
    here: "Connect this iPhone to return to PulsHealth, then tap Save & Apply in the app.",
    hereSteps: "On this iPhone?", elsewhere: "your iPhone's camera", apply: "tap Save & Apply",
    install: "Install PulsHealth from the App Store first. This code lets an iPhone upload to your records,", again: "Connect this iPhone",
    name: "Name this iPhone", example: "My iPhone",
  },
  android: {
    connect: "Connect this phone to return to PulsHealth, then confirm in the app.",
    here: "Connect this phone to return to PulsHealth, then confirm in the app.",
    hereSteps: "On this phone?", elsewhere: "your phone's camera", apply: "confirm in the app",
    install: "Install PulsHealth from Google Play first. This code lets a phone upload to your records,", again: "Connect this phone",
    name: "Name this phone", example: "My phone",
  },
  any: {
    connect: "Connect a phone to get its pairing link and QR code, then confirm in the app to start syncing.",
    here: "", hereSteps: "On this phone?", elsewhere: "your phone's camera", apply: "confirm in the app",
    install: "Install PulsHealth from Google Play or the App Store first. This code lets a phone upload to your records,", again: "Connect a phone",
    name: "Name this phone", example: "My phone",
  },
};

// The account page's "Connect this iPhone" (or phone). On the phone itself, the
// button that comes back opens PulsHealth with the pairing code (the app asks
// before it uses it); anywhere else, scan the code with the phone's camera.
export function ConnectPhone({ phone, returnToApp = false }: { phone: PhoneChoice; returnToApp?: boolean }) {
  const [state, action, pending] = useActionState<ConnectState, FormData>(connectIphone, null);
  const words = WORDS[phone];
  if (state?.ok) {
    return (
      <div className="panel" style={{ padding: 20, maxWidth: 560 }}>
        <div style={{ fontSize: 14, lineHeight: 1.55, marginBottom: 14 }}>
          <strong>{words.hereSteps}</strong> Tap Open in PulsHealth{phone === "iphone" && ", confirm if asked"}, then {words.apply}{phone === "iphone" && " in the app"}.
          <strong> On a computer?</strong> Scan the code with {words.elsewhere}{phone === "iphone" && ", confirm in PulsHealth"}, then {words.apply}.
          It is shown once; reload the page and it is gone.
        </div>
        <a href={state.link} className="btn btn-primary" style={{ marginBottom: 16 }}>
          Open in PulsHealth
        </a>
        <div
          style={{ width: 240, height: 240, borderRadius: 12, overflow: "hidden", background: "#fff" }}
          // Built on the server by lib/qr.ts from our own pairing link: a
          // single <svg> with a <rect> and a <path>, nothing executable.
          dangerouslySetInnerHTML={{ __html: state.svg }}
        />
        <p className="form-hint" style={{ margin: "12px 0 0", lineHeight: 1.5 }}>
          Don&apos;t have the app? {words.install} so don&apos;t share it; if it leaks, disconnect it below.
        </p>
      </div>
    );
  }
  const route = PHONES[phone === "android" ? "android" : "iphone"].route;
  return (
    <form action={returnToApp ? route : action} method={returnToApp ? "post" : undefined} className="panel" style={{ padding: "20px 20px 18px", maxWidth: 560 }}>
      <p style={{ margin: "0 0 16px", fontSize: 14, lineHeight: 1.55 }}>
        {returnToApp ? words.here : words.connect}
      </p>
      <div className="form-field">
        <label htmlFor="device-name">{words.name}</label>
        <input id="device-name" name="name" type="text" maxLength={100} placeholder={words.example} />
      </div>
      <button type="submit" className="btn btn-primary" disabled={pending}>
        {pending ? "Connecting…" : words.again}
      </button>
      {state && !state.ok && (
        <div className="form-message error" role="alert" style={{ margin: "14px 0 0" }}>
          {state.error}
        </div>
      )}
    </form>
  );
}
