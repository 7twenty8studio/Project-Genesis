"use client";

// A text box that shows bold, italic and underline as they look (owner's
// choice, 30 November 2026), for an outline's headings, paragraphs and lists.
// The outline keeps plain text with "**", "*" and "__" marks (emphasis.ts),
// the same text the guest page and the apps read; this box only shows it
// formatted and writes it back from what's on screen. Blanks ("[[…]]") are
// shown as typed, so Make Blank and its answers work as before.

import { useLayoutEffect, useRef, type KeyboardEvent, type ReactNode } from "react";
import type { Translate } from "@/lib/i18n";
import { emphasisRuns, markupFromRuns, replaceInRuns, withoutEmphasis, type Run } from "@/lib/emphasis";
import { linesFromHtml } from "@/lib/import/html";

export type Tool = "bold" | "italic" | "underline";

type Props = {
  id: string;
  t: Translate;
  label: string;
  value: string;
  onChange: (markup: string) => void;
  onBlur?: () => void;
  /** Return starts a new line (paragraphs, lists); a heading stays on one line. */
  multiline: boolean;
  tools: Tool[];
  className?: string;
  /** Extra classes for the text box itself (a heading's size and weight). */
  boxClassName?: string;
  describedBy?: string;
  minLines?: number;
  /** Shown at the end of the formatting row (a heading's size menu), so it lines up with the buttons, not the text. */
  accessory?: ReactNode;
};

export function RichText({ id, t, label, value, onChange, onBlur, multiline, tools, className = "", boxClassName = "", describedBy, minLines = 1, accessory }: Props) {
  const box = useRef<HTMLDivElement>(null);
  const shown = useRef<string | null>(null);

  // Draw the text when it changed from outside (first show, Make Blank, an import); never while it's what was typed.
  useLayoutEffect(() => {
    const el = box.current;
    if (!el || shown.current === value) return;
    el.innerHTML = htmlFromMarkup(value);
    shown.current = value;
  }, [value]);

  const emit = () => {
    const el = box.current;
    if (!el) return;
    const markup = markupFromRuns(readRuns(el).runs);
    shown.current = markup;
    if (markup !== value) onChange(markup);
  };

  const apply = (tool: Tool) => {
    box.current?.focus();
    document.execCommand(tool);
    emit();
  };

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const mod = e.metaKey || e.ctrlKey;
    const key = e.key.toLowerCase();
    if (mod && !e.altKey && (key === "b" || key === "i" || key === "u")) {
      e.preventDefault();
      const tool: Tool = key === "b" ? "bold" : key === "i" ? "italic" : "underline";
      if (tools.includes(tool)) apply(tool);
      return;
    }
    if (e.key === "Enter") {
      e.preventDefault();
      if (multiline) {
        document.execCommand("insertLineBreak");
        emit();
      }
    }
  };

  return (
    <div className={className}>
      {tools.length || accessory ? (
        <div className="mb-1 flex items-center gap-2">
        <div role="toolbar" aria-label={t("Formatting")} aria-controls={id} className="flex gap-1">
          {tools.map((tool) => (
            <button
              key={tool}
              type="button"
              // Keeps the selection in the text box while the button is pressed.
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => apply(tool)}
              title={tool === "bold" ? t("Bold (⌘B)") : tool === "italic" ? t("Italic (⌘I)") : t("Underline (⌘U)")}
              aria-label={tool === "bold" ? t("Bold") : tool === "italic" ? t("Italic") : t("Underline")}
              className="inline-flex size-9 items-center justify-center rounded-lg border border-border text-base hover:bg-surface-2 focus-visible:outline focus-visible:outline-2"
            >
              <span aria-hidden="true" className={tool === "bold" ? "font-bold" : tool === "italic" ? "font-serif italic" : "underline underline-offset-2"}>
                {tool === "bold" ? "B" : tool === "italic" ? "I" : "U"}
              </span>
            </button>
          ))}
        </div>
        {accessory ? <div className="ml-auto">{accessory}</div> : null}
        </div>
      ) : null}
      <div
        ref={box}
        id={id}
        role="textbox"
        aria-multiline={multiline}
        aria-label={label}
        aria-describedby={describedBy}
        contentEditable
        suppressContentEditableWarning
        spellCheck
        data-rich-text=""
        className={`rich-text w-full whitespace-pre-wrap break-words rounded-xl border border-border bg-surface px-3 py-2.5 text-base text-foreground focus:outline focus:outline-2 focus:outline-copper ${boxClassName}`}
        style={{ minHeight: `${minLines * 1.6 + 1.3}rem` }}
        onInput={emit}
        onBlur={() => {
          emit();
          onBlur?.();
        }}
        onKeyDown={onKeyDown}
        onPaste={(e) => {
          // Pasted words keep bold, italic and underline, nothing else (no colors, fonts or links).
          e.preventDefault();
          const html = e.clipboardData.getData("text/html");
          let markup = html ? linesFromHtml(html.replace(/<!--[\s\S]*?-->/g, "").replace(/[\r\n\t]+/g, " ")).lines.map((l) => l.text).join("\n") : "";
          if (!markup) markup = e.clipboardData.getData("text/plain").replace(/\r\n?/g, "\n");
          if (!multiline) markup = markup.replace(/\s*\n\s*/g, " ");
          document.execCommand("insertHTML", false, htmlFromMarkup(markup));
          emit();
        }}
        onDrop={(e) => e.preventDefault()}
      />
    </div>
  );
}

/** The selection in a rich text box as offsets in its words (marks left out), or null when it isn't in the box. */
export function richSelection(el: HTMLElement): { start: number; end: number } | null {
  const read = readRuns(el);
  return read.start === null || read.end === null ? null : { start: read.start, end: read.end };
}

/** A rich text box's text after replacing the words from `start` to `end` (Make Blank). */
export function richReplace(el: HTMLElement, start: number, end: number, words: string): string {
  return markupFromRuns(replaceInRuns(readRuns(el).runs, start, end, words));
}

/** The words a rich text box shows, without marks. */
export function richWords(el: HTMLElement): string {
  return withoutEmphasis(markupFromRuns(readRuns(el).runs));
}

function escape(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

/** The box's HTML for the outline's text: <strong>, <em> and <u> only, line breaks as <br>. */
export function htmlFromMarkup(markup: string): string {
  let html = "";
  for (const run of emphasisRuns(markup)) {
    let piece = escape(run.text).replace(/\n/g, "<br>");
    if (run.underline) piece = `<u>${piece}</u>`;
    if (run.italic) piece = `<em>${piece}</em>`;
    if (run.bold) piece = `<strong>${piece}</strong>`;
    html += piece;
  }
  // A last empty line needs a <br> of its own to show.
  return markup.endsWith("\n") ? `${html}<br>` : html;
}

type Look = Omit<Run, "text">;

/**
 * What's on screen as runs, whatever markup the browser made while editing
 * (<b>, <strong>, <i>, <em>, <u>, styled spans, <div> or <br> lines), and
 * where the selection is, in the words' offsets.
 */
function readRuns(root: HTMLElement): { runs: Run[]; start: number | null; end: number | null } {
  const runs: Run[] = [];
  let length = 0;
  let start: number | null = null;
  let end: number | null = null;
  const selection = typeof window !== "undefined" ? window.getSelection() : null;
  const range = selection && selection.rangeCount ? selection.getRangeAt(0) : null;
  const inBox = range && root.contains(range.startContainer) && root.contains(range.endContainer) ? range : null;

  const push = (text: string, look: Look) => {
    if (!text) return;
    const last = runs[runs.length - 1];
    if (last && last.bold === look.bold && last.italic === look.italic && last.underline === look.underline) last.text += text;
    else runs.push({ text, ...look });
    length += text.length;
  };
  const endsLine = () => runs.length === 0 || runs[runs.length - 1].text.endsWith("\n");
  const mark = (node: Node, offset: number) => {
    if (!inBox) return;
    if (node === inBox.startContainer && offset === inBox.startOffset) start = length;
    if (node === inBox.endContainer && offset === inBox.endOffset) end = length;
  };

  const walk = (node: Node, look: Look) => {
    node.childNodes.forEach((child, index) => {
      mark(node, index);
      if (child.nodeType === Node.TEXT_NODE) {
        const text = (child.textContent ?? "").replace(/ /g, " ").replace(/​/g, "");
        if (inBox && child === inBox.startContainer) start = length + Math.min(inBox.startOffset, text.length);
        if (inBox && child === inBox.endContainer) end = length + Math.min(inBox.endOffset, text.length);
        push(text, look);
        return;
      }
      if (!(child instanceof HTMLElement)) return;
      const tag = child.tagName;
      if (tag === "BR") {
        push("\n", look);
        return;
      }
      const block = tag === "DIV" || tag === "P" || tag === "LI";
      if (block && !endsLine()) push("\n", look);
      walk(child, lookOf(child, look));
      mark(child, child.childNodes.length);
    });
    mark(node, node.childNodes.length);
  };
  walk(root, { bold: false, italic: false, underline: false });

  // The browser's own last <br> isn't a line the pastor typed.
  const last = runs[runs.length - 1];
  if (last?.text.endsWith("\n")) {
    last.text = last.text.slice(0, -1);
    if (!last.text) runs.pop();
    length -= 1;
    if (start !== null) start = Math.min(start, length);
    if (end !== null) end = Math.min(end, length);
  }
  return { runs, start, end };
}

function lookOf(el: HTMLElement, look: Look): Look {
  const next = { ...look };
  const tag = el.tagName;
  if (tag === "B" || tag === "STRONG") next.bold = true;
  if (tag === "I" || tag === "EM") next.italic = true;
  if (tag === "U") next.underline = true;
  const { fontWeight, fontStyle, textDecoration, textDecorationLine } = el.style;
  if (fontWeight) next.bold = fontWeight === "bold" || fontWeight === "bolder" || Number(fontWeight) >= 600;
  if (fontStyle) next.italic = fontStyle === "italic" || fontStyle === "oblique";
  const decoration = textDecorationLine || textDecoration;
  if (decoration) next.underline = decoration.includes("underline");
  return next;
}
