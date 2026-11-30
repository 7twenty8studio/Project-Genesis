// Mammoth's HTML (DOCX import) to Lines, without a browser DOM so the same
// code runs in Node tests. Mammoth writes plain, well-formed HTML: h1–h6, p,
// ul/ol/li, blockquote, table/tr/td, strong/em/a/sup/img, br.
import { looksLikeReference, type Line, type LineStyle } from "./lines.ts";
import { markupFromRuns, withoutEmphasis, type Run } from "../emphasis.ts";

export interface HtmlNotes {
  tables: number;
  images: number;
  footnotes: number;
}

const ENTITIES: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " };

function decode(text: string): string {
  return text.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (m, code: string) => {
    if (code[0] === "#") return String.fromCodePoint(code[1].toLowerCase() === "x" ? parseInt(code.slice(2), 16) : parseInt(code.slice(1), 10));
    return ENTITIES[code.toLowerCase()] ?? m;
  });
}

interface Token {
  kind: "open" | "close" | "text" | "void";
  name: string;
  attrs: string;
  text: string;
}

function tokenize(html: string): Token[] {
  const tokens: Token[] = [];
  // "<!DOCTYPE …>" (Apple Notes, Pages) and "<?xml …?>" are skipped, never read as words; a stray "<" stays text.
  const re = /<[!?][^>]*>|<(\/?)([a-zA-Z0-9]+)([^>]*?)(\/?)>|([^<]+|<)/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(html))) {
    if (m[2] === undefined && m[5] === undefined) continue;
    if (m[5] !== undefined) tokens.push({ kind: "text", name: "", attrs: "", text: decode(m[5]) });
    else {
      const name = m[2].toLowerCase();
      const isVoid = m[4] === "/" || name === "br" || name === "img";
      tokens.push({ kind: m[1] ? "close" : isVoid ? "void" : "open", name, attrs: m[3], text: "" });
    }
  }
  return tokens;
}

/**
 * Lines in document order. Tables are flattened (each cell's paragraphs in
 * reading order) and images left out, both counted for the review list.
 * Footnote markers ("[1]") are dropped from the text and the footnotes
 * themselves come last, as paragraphs, so none of their words is lost.
 */
export function linesFromHtml(source: string, options: { boldLinesAsHeadings?: boolean } = {}): { lines: Line[]; notes: HtmlNotes } {
  const notes: HtmlNotes = { tables: 0, images: 0, footnotes: 0 };
  // Footnote reference markers and their back links are Mammoth's, not the document's words.
  const html = source
    .replace(/<sup><a href="#(?:foot|end)note-\d+"[^>]*>\[\d+\]<\/a><\/sup>/g, "")
    .replace(/\s*<a href="#(?:foot|end)note-ref-\d+"[^>]*>↑<\/a>/g, "");
  const lines: Line[] = [];
  const footnoteLines: Line[] = [];
  const stack: string[] = [];
  const lists: ("ul" | "ol")[] = [];
  // The words so far, each character with its look (bold, italic, underline), written as "**", "*", "__" marks (emphasis.ts).
  let buffer: { ch: string; look: Look }[] = [];
  let style: LineStyle = "p";
  let footnoteDepth = 0;
  const looks: { name: string; look: Partial<Look> }[] = [];
  const currentLook = (): Look => Object.assign({ bold: false, italic: false, underline: false }, ...looks.map((l) => l.look));
  const append = (text: string) => {
    const look = currentLook();
    for (const ch of text) buffer.push({ ch, look });
  };

  const listStyle = (): LineStyle => (lists.length ? (lists[lists.length - 1] === "ol" ? "number" : "bullet") : "p");
  const flush = () => {
    let lineStyle: LineStyle = footnoteDepth > 0 ? "p" : style;
    // Pasted text: a short paragraph that is all bold is a heading ("Principais Pontos Abordados"), unless it's a reference by itself ("2 Pedro 3:8"), which becomes a passage.
    if (options.boldLinesAsHeadings && lineStyle === "p" && allBold(buffer)) {
      const words = buffer.map((c) => c.ch).join("").replace(/\s+/g, " ").trim();
      if (words.length <= 100 && !looksLikeReference(words)) lineStyle = "h3";
    }
    const text = markupFromRuns(tidy(buffer, lineStyle.startsWith("h")));
    if (text) (footnoteDepth > 0 ? footnoteLines : lines).push({ text, style: lineStyle });
    buffer = [];
  };

  for (const token of tokenize(html)) {
    const name = token.name;
    if (token.kind === "text") {
      append(token.text);
    } else if (token.kind === "void") {
      if (name === "br") append("\n");
      if (name === "img") notes.images++;
    } else if (token.kind === "open") {
      const look = lookOf(name, token.attrs);
      if (look) looks.push({ name, look });
      stack.push(name);
      if (/^h[1-6]$/.test(name)) {
        flush();
        style = name === "h1" ? "h1" : name === "h2" ? "h2" : "h3";
      } else if (name === "p" || name === "div") {
        flush();
        style = stack.includes("blockquote") ? "quote" : stack.includes("li") ? listStyle() : "p";
      } else if (name === "li") {
        flush();
        if (/id="(?:foot|end)note-\d+"/.test(token.attrs)) {
          footnoteDepth++;
          notes.footnotes++;
        }
        style = listStyle();
      } else if (name === "ul" || name === "ol") {
        flush();
        lists.push(name);
      } else if (name === "blockquote") {
        flush();
        style = "quote";
      } else if (name === "table") {
        flush();
        notes.tables++;
      } else if (name === "td" || name === "th") {
        flush();
        style = "p";
      }
    } else {
      const lookIndex = looks.map((l) => l.name).lastIndexOf(name);
      if (lookIndex >= 0) looks.splice(lookIndex, 1);
      const index = stack.lastIndexOf(name);
      if (index >= 0) stack.splice(index);
      if (/^h[1-6]$/.test(name) || ["p", "div", "li", "td", "th", "blockquote"].includes(name)) {
        flush();
        if (name === "li" && footnoteDepth > 0 && !stack.includes("li")) footnoteDepth = 0;
        style = stack.includes("li") ? listStyle() : stack.includes("blockquote") ? "quote" : "p";
      } else if (name === "ul" || name === "ol") {
        flush();
        lists.pop();
        style = stack.includes("li") ? listStyle() : "p";
      }
    }
  }
  flush();
  return { lines: [...lines, ...footnoteLines], notes };
}

type Look = Omit<Run, "text">;

/** Every letter bold, on one line. */
function allBold(chars: { ch: string; look: Look }[]): boolean {
  const letters = chars.filter((c) => !/\s/.test(c.ch));
  return letters.length > 0 && letters.every((c) => c.look.bold) && !chars.map((c) => c.ch).join("").trim().includes("\n");
}

/** How an element changes the look of the words inside it: <b>, <strong>, <i>, <em>, <u>, or a span's style (Google Docs). */
function lookOf(name: string, attrs: string): Partial<Look> | null {
  const look: Partial<Look> = {};
  if (name === "b" || name === "strong") look.bold = true;
  if (name === "i" || name === "em") look.italic = true;
  if (name === "u" || name === "ins") look.underline = true;
  const css = /style\s*=\s*"([^"]*)"/i.exec(attrs)?.[1] ?? /style\s*=\s*'([^']*)'/i.exec(attrs)?.[1] ?? "";
  const weight = /font-weight\s*:\s*([a-z0-9]+)/i.exec(css)?.[1];
  if (weight) look.bold = weight === "bold" || weight === "bolder" || Number(weight) >= 600;
  const italic = /font-style\s*:\s*([a-z]+)/i.exec(css)?.[1];
  if (italic) look.italic = italic === "italic" || italic === "oblique";
  const decoration = /text-decoration(?:-line)?\s*:\s*([^;]+)/i.exec(css)?.[1];
  if (decoration) look.underline = /underline/i.test(decoration);
  return Object.keys(look).length ? look : null;
}

/** Spaces collapsed as HTML shows them, the line trimmed, and runs of one look. A heading is bold already, so its bold isn't kept. */
function tidy(chars: { ch: string; look: Look }[], heading: boolean): Run[] {
  const out: { ch: string; look: Look }[] = [];
  for (const c of chars) {
    const ch = c.ch === "\t" || c.ch === "\u00a0" ? " " : c.ch;
    const last = out[out.length - 1];
    if (ch === " " && (!last || last.ch === " " || last.ch === "\n")) continue;
    if (ch === "\n" && last?.ch === " ") out.pop();
    out.push({ ch, look: c.look });
  }
  while (out.length && /\s/.test(out[out.length - 1].ch)) out.pop();
  while (out.length && /\s/.test(out[0].ch)) out.shift();
  const runs: Run[] = [];
  for (const { ch, look } of out) {
    const l = heading ? { ...look, bold: false } : look;
    const last = runs[runs.length - 1];
    if (last && last.bold === l.bold && last.italic === l.italic && last.underline === l.underline) last.text += ch;
    else runs.push({ text: ch, ...l });
  }
  return runs;
}

/**
 * Formatted text pasted from a web page, an AI chat (Gemini, ChatGPT) or a
 * document, as the Markdown the paste box reads: headings "#", lists "-" /
 * "1.", quotes ">", paragraphs apart. A paragraph that is all bold and short
 * ("<p><strong>Principais Pontos</strong></p>") is a heading; bold, italic
 * and underline inside a line are kept as "**", "*" and "__" (emphasis.ts).
 * Null when the HTML carries nothing beyond plain paragraphs, so the plain
 * text is pasted as it is.
 */
export function markdownFromPastedHtml(html: string): string | null {
  const cleaned = html
    .replace(/<!--[\s\S]*?-->/g, "")
    .replace(/<(head|style|script|title|meta)\b[\s\S]*?<\/\1>/gi, "")
    .replace(/<(meta|link)\b[^>]*>/gi, "")
    // In HTML, line breaks in the source are spaces; <br> is the line break.
    .replace(/[\r\n\t]+/g, " ");
  const { lines } = linesFromHtml(cleaned, { boldLinesAsHeadings: true });
  if (!lines.some((line) => line.style !== "p" || withoutEmphasis(line.text) !== line.text)) return null;
  const marks: Record<LineStyle, string> = { h1: "# ", h2: "## ", h3: "### ", p: "", bullet: "- ", number: "1. ", quote: "> " };
  const out: string[] = [];
  lines.forEach((line, i) => {
    const text = line.style === "quote" ? line.text.split("\n").join("\n> ") : line.text;
    // List items of one list stay together; everything else is set apart by a blank line.
    const previous = lines[i - 1];
    if (i > 0 && !(previous.style === line.style && (line.style === "bullet" || line.style === "number"))) out.push("");
    out.push(marks[line.style] + text);
  });
  return out.join("\n");
}
