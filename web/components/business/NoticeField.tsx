"use client";

import { useState } from "react";

import { NOTICE_MAX } from "@/lib/business/definition";
import { Segments } from "./CollectionForm";

/** The privacy notice: a link, or the text itself for a business without a page for it. */
export function NoticeField({ url, text }: { url: string | null; text: string | null }) {
  const [how, setHow] = useState<"link" | "text">(text === null ? "link" : "text");
  const [link, setLink] = useState(url ?? "");
  const [words, setWords] = useState(text ?? "");
  const [problem, setProblem] = useState("");
  const read = async (file: File | undefined) => {
    if (!file) return;
    const content = file.size > NOTICE_MAX * 4 ? null : await file.text().catch(() => null);
    // A Word file or a PDF read as text is noise with NULs or replacement characters in it.
    if (content === null || /[\u0000\uFFFD]/.test(content)) return setProblem("That is not a text file. Copy the text and paste it here.");
    setProblem("");
    setWords(content);
  };
  return (
    <div className="biz-field">
      <span>Your privacy notice</span>
      <input type="hidden" name="notice" value={how} />
      <div><Segments label="Your privacy notice" value={how} options={[["link", "Link"], ["text", "Text"]]} onPick={setHow} small /></div>
      {how === "link" ? (
        <input className="biz-input" name="privacy" type="url" required maxLength={500} aria-label="Link to your privacy notice" value={link} placeholder="https://example.com/privacy" onChange={(e) => setLink(e.target.value)} />
      ) : (
        <>
          <textarea className="biz-input" name="noticeText" rows={8} required maxLength={NOTICE_MAX} aria-label="Text of your privacy notice" value={words} placeholder="Paste your privacy notice" onChange={(e) => setWords(e.target.value)} />
          <label className="biz-btn small" style={{ alignSelf: "flex-start", position: "relative" }}>
            Choose a text file
            <input type="file" accept=".txt,.md,text/plain" onChange={(e) => { void read(e.target.files?.[0]); e.target.value = ""; }} style={{ position: "absolute", inset: 0, opacity: 0, cursor: "pointer", width: "100%" }} />
          </label>
          {problem && <p className="biz-msg error" role="alert">{problem}</p>}
        </>
      )}
    </div>
  );
}
