import { Fragment, type ReactNode } from "react";

/** Shows "\n" as a line break. */
export function Lines({ text }: { text: string }) {
  return text.split("\n").map((line, index) => <Fragment key={line}>{index > 0 && <><br /> </>}{line}</Fragment>);
}

/** Turns the [words] in brackets into a link. */
export function WithLink({ text, link }: { text: string; link: (words: string) => ReactNode }) {
  const [before, words, after] = text.split(/[[\]]/);
  return <>{before}{link(words)}{after}</>;
}
