"use client";

import { useState } from "react";

import { setupLink } from "@/lib/business/setupLink";

import { CopyButton } from "./client";
import { type Asked, USUAL } from "@/lib/business/choose";
import { AskAi } from "./AskAi";
import { TypePicker } from "./TypePicker";

/** Free setup links, made entirely in this browser: nothing typed here is sent anywhere. */
export function LinkBuilder() {
  const [asked, setAsked] = useState<Asked>(USUAL);
  const [url, setUrl] = useState("");
  const [token, setToken] = useState("");
  const [user, setUser] = useState("");
  const link = setupLink({ url, token, user, asked });
  return (
    <div className="biz-cols" style={{ alignItems: "flex-start", gap: 24 }}>
      <div className="biz-panel" style={{ flex: "1 1 460px" }}>
        <h2>What to ask for</h2>
        <AskAi onLoad={({ types, daily, aggregates, workouts, routes }) => setAsked({ types, daily, aggregates, workouts, routes: routes === "required" ? "optional" : routes })} />
        <TypePicker value={asked} onChange={setAsked} routesRequired={false} />
      </div>
      <div className="biz-stack" style={{ flex: "1 1 360px" }}>
        <div className="biz-panel biz-stack">
          <label className="biz-field"><span>Your server’s address</span><input className="biz-input" type="url" value={url} placeholder="https://sync.example.com" onChange={(e) => setUrl(e.target.value)} /></label>
          <label className="biz-field"><span>Token for this person</span><input className="biz-input biz-mono" value={token} autoComplete="off" spellCheck={false} onChange={(e) => setToken(e.target.value)} /></label>
          <label className="biz-field">
            <span>Their id on your server</span>
            <input className="biz-input biz-mono" value={user} spellCheck={false} placeholder="A UUID you choose" onChange={(e) => setUser(e.target.value)} />
          </label>
          <div><button className="biz-btn small" type="button" onClick={() => setUser(crypto.randomUUID())}>New id</button></div>
        </div>
        <div className="biz-panel biz-stack">
          <h2>Their link</h2>
          {link.ok ? (
            <>
              <p className="biz-code wrap">{link.url}</p>
              <p className="biz-soft biz-small">You are responsible for the data you receive. Tell people what you do with it.</p>
              <div><CopyButton text={link.url} label="Copy link" className="biz-btn primary" /></div>
              <p className="biz-muted biz-small">Send it only to them. It contains their token.</p>
            </>
          ) : (
            <p className="biz-muted">{link.missing}</p>
          )}
        </div>
      </div>
    </div>
  );
}
