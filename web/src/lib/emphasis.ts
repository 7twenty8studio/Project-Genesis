// Bold, italic and underline in a church sermon's outline: "**bold**",
// "*italic*" and "__underline__" in headings, paragraphs and list items
// (pasted from Gemini or Google Docs, imported from Word, or Studio's
// formatting buttons). The same reading as SermonEmphasis on iOS and
// Android; shared cases in supabase/functions/_shared/fixtures/emphasis.json.
// Pure: only decides how words look; never changes a word.

export interface Run {
  text: string;
  bold: boolean;
  italic: boolean;
  underline: boolean;
}

type Mark = "**" | "*" | "__";
const STYLE: Record<Mark, "bold" | "italic" | "underline"> = { "**": "bold", "*": "italic", "__": "underline" };
const WORD = /[\p{L}\p{N}]/u;

/**
 * The text in runs. A mark pair counts when it's on one line, the words
 * inside don't start or end with a space, and it isn't inside a word
 * ("2*3*4", "snake__case"); marks of different kinds may nest. Anything
 * else stays as typed.
 */
export function emphasisRuns(text: string): Run[] {
  const runs: Run[] = [];
  parse(text, { bold: false, italic: false, underline: false }, runs);
  return runs;
}

function parse(text: string, style: Omit<Run, "text">, runs: Run[]) {
  let plain = "";
  const add = (words: string, s: Omit<Run, "text">) => {
    if (!words) return;
    const last = runs[runs.length - 1];
    if (last && last.bold === s.bold && last.italic === s.italic && last.underline === s.underline) last.text += words;
    else runs.push({ text: words, ...s });
  };
  let i = 0;
  while (i < text.length) {
    const mark = markAt(text, i);
    const close = mark ? closing(text, i, mark) : -1;
    if (mark && close >= 0) {
      add(plain, style);
      plain = "";
      parse(text.slice(i + mark.length, close), { ...style, [STYLE[mark]]: true }, runs);
      i = close + mark.length;
    } else {
      const step = mark ? mark.length : 1;
      plain += text.slice(i, i + step);
      i += step;
    }
  }
  add(plain, style);
}

function markAt(text: string, i: number): Mark | null {
  if (text.startsWith("**", i)) return "**";
  if (text.startsWith("__", i)) return "__";
  if (text[i] === "*") return "*";
  return null;
}

/** Where the pair opened at `open` closes, or -1. */
function closing(text: string, open: number, mark: Mark): number {
  if (open > 0 && WORD.test(text[open - 1])) return -1;
  const start = open + mark.length;
  if (start >= text.length || /\s/.test(text[start])) return -1;
  let j = start;
  while (j < text.length) {
    if (text[j] === "\n") return -1;
    const here = markAt(text, j);
    if (!here) {
      j += 1;
      continue;
    }
    const closes = j > start && text.startsWith(mark, j) && !/\s/.test(text[j - 1]) && !(j + mark.length < text.length && WORD.test(text[j + mark.length]));
    // A pair of another kind inside is read whole ("*a **b** c*"); stars that can't open one may close this one ("***Both***").
    const inner = here === mark ? -1 : closing(text, j, here);
    if (closes && inner < 0) return j;
    j = inner >= 0 ? inner + here.length : j + here.length;
  }
  return -1;
}

/** The words without the marks (Copy, menus, section names, the word-for-word check). */
export function withoutEmphasis(text: string): string {
  return emphasisRuns(text).map((r) => r.text).join("");
}

/** Text written back from runs, with the fewest marks: the inverse of emphasisRuns for what it reads. */
export function markupFromRuns(runs: Run[]): string {
  let out = "";
  for (const run of runs) {
    if (!run.text) continue;
    // Marks go around the words, never around the spaces at their edges (a pair can't start or end with one).
    const [, lead, core, trail] = /^(\s*)([\s\S]*?)(\s*)$/.exec(run.text)!;
    if (!core) {
      out += run.text;
      continue;
    }
    const lines = core.split("\n").map((line) => {
      if (!line.trim()) return line;
      const [, l, c, t] = /^(\s*)([\s\S]*?)(\s*)$/.exec(line)!;
      let marked = c;
      if (run.italic) marked = `*${marked}*`;
      if (run.bold) marked = `**${marked}**`;
      if (run.underline) marked = `__${marked}__`;
      return l + marked + t;
    });
    out += lead + lines.join("\n") + trail;
  }
  return out;
}

/** The runs with the words from `start` to `end` (offsets in the words, marks left out) replaced by `words`, in the look of the first word replaced. */
export function replaceInRuns(runs: Run[], start: number, end: number, words: string): Run[] {
  const out: Run[] = [];
  let at = 0;
  let placed = false;
  const place = (look: Omit<Run, "text">) => {
    placed = true;
    out.push({ text: words, bold: look.bold, italic: look.italic, underline: look.underline });
  };
  for (const run of runs) {
    const from = at;
    const to = (at += run.text.length);
    if (to <= start) {
      out.push(run);
      continue;
    }
    if (placed) {
      if (to > end) out.push({ ...run, text: run.text.slice(Math.max(0, end - from)) });
      continue;
    }
    if (start > from) out.push({ ...run, text: run.text.slice(0, start - from) });
    place(run);
    if (end < to) out.push({ ...run, text: run.text.slice(Math.max(0, end - from)) });
  }
  if (!placed) place(runs[runs.length - 1] ?? { text: "", bold: false, italic: false, underline: false });
  const merged: Run[] = [];
  for (const run of out) {
    const last = merged[merged.length - 1];
    if (!run.text) continue;
    if (last && last.bold === run.bold && last.italic === run.italic && last.underline === run.underline) last.text += run.text;
    else merged.push({ text: run.text, bold: run.bold, italic: run.italic, underline: run.underline });
  }
  return merged;
}
