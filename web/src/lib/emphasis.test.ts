import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { emphasisRuns, markupFromRuns, withoutEmphasis } from "./emphasis.ts";

const fixture = JSON.parse(readFileSync(new URL("../../../supabase/functions/_shared/fixtures/emphasis.json", import.meta.url), "utf8")) as {
  cases: { name: string; text: string; runs: [string, string][] }[];
};
const flags = (r: { bold: boolean; italic: boolean; underline: boolean }) => `${r.bold ? "b" : ""}${r.italic ? "i" : ""}${r.underline ? "u" : ""}`;

test("formatting reads the shared cases (iOS and Android read them too)", () => {
  for (const c of fixture.cases) {
    assert.deepEqual(emphasisRuns(c.text).map((r) => [r.text, flags(r)]), c.runs, c.name);
    assert.equal(withoutEmphasis(c.text), c.runs.map(([t]) => t).join(""), c.name);
  }
});

const looks = (runs: ReturnType<typeof emphasisRuns>) => runs.flatMap((r) => [...r.text].filter((ch) => !/\s/.test(ch)).map((ch) => ch + flags(r)));

test("runs written back as marks read the same", () => {
  for (const c of fixture.cases) {
    const runs = emphasisRuns(c.text);
    const again = markupFromRuns(runs);
    // Each word keeps its look (the spaces around marks may lose theirs).
    assert.deepEqual(looks(emphasisRuns(again)), looks(runs), `${c.name}: ${again}`);
  }
  assert.equal(markupFromRuns([{ text: "Both", bold: true, italic: true, underline: false }]), "***Both***");
  assert.deepEqual(emphasisRuns("***Both***").map(flags), ["bi"]);
  assert.equal(markupFromRuns([{ text: "Label: ", bold: true, italic: false, underline: false }, { text: "rest", bold: false, italic: false, underline: false }]), "**Label:** rest");
});

test("replacing words keeps the looks around them (Make Blank in the rich editor)", async () => {
  const { replaceInRuns } = await import("./emphasis.ts");
  const runs = emphasisRuns("**Give thanks** always");
  assert.equal(markupFromRuns(replaceInRuns(runs, 5, 11, "[[thanks]]")), "**Give [[thanks]]** always");
  assert.equal(markupFromRuns(replaceInRuns(runs, 11, 11, "!")), "**Give thanks**! always");
  assert.equal(markupFromRuns(replaceInRuns(runs, 3, 16, "")), "**Giv**ys");
  assert.equal(markupFromRuns(replaceInRuns(emphasisRuns("abc"), 3, 3, "d")), "abcd");
  assert.equal(markupFromRuns(replaceInRuns(emphasisRuns("abc"), 0, 0, "x")), "xabc");
});
