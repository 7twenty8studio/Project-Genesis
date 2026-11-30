import { test } from "node:test";
import assert from "node:assert/strict";
import { blocksFromLines, linesFromText, mayQuoteScripture, referenceWithNote, scriptureBlocks, scriptureLine } from "./lines.ts";
import { missingRuns, outlineWords, sourceWords } from "./completeness.ts";
import { appendReview, reviewDone, reviewItems, stillOpen } from "./review.ts";
import { markdownFromPastedHtml } from "./html.ts";

const en = { language: "en" } as const;

test("pasted Markdown keeps every line and its kind", () => {
  const lines = linesFromText("# Rest for the weary\n\nCome to me.\nAll of you.\n\n- Tired\n- Burdened\n1. Come\n2) Learn\n\n> Take my yoke\n> upon you\n\nAmen");
  assert.deepEqual(lines, [
    { text: "Rest for the weary", style: "h1" },
    { text: "Come to me.\nAll of you.", style: "p" },
    { text: "Tired", style: "bullet" },
    { text: "Burdened", style: "bullet" },
    { text: "Come", style: "number" },
    { text: "Learn", style: "number" },
    { text: "Take my yoke\nupon you", style: "quote" },
    { text: "Amen", style: "p" },
  ]);
  const blocks = blocksFromLines(lines, en);
  assert.deepEqual(blocks.map((b) => b.kind), ["heading", "paragraph", "list", "list", "quote", "paragraph"]);
});

test("a reference on its own line becomes Scripture, kept as written", () => {
  const ref = scriptureLine("Matthew 11:28-30 (NIV) “Come to me, all you who are weary”", en);
  assert.equal(ref?.raw, "Matthew 11:28-30");
  assert.equal(ref?.label, "NIV");
  assert.equal(ref?.quote, "“Come to me, all you who are weary”");
  assert.equal(ref?.start, 40011028);
  assert.equal(ref?.end, 40011030);
  assert.equal(scriptureLine("Juan 3:16 – RVR1960", { language: "es" })?.label, "RVR1960");
  assert.equal(scriptureLine("Romans 8", en)?.end, 45008039);
});

test("a sentence that mentions a verse stays a paragraph", () => {
  assert.equal(scriptureLine("John 3:16 is the best-known verse in the Bible.", en), null);
  assert.equal(scriptureLine("Grace is enough", en), null);
  const [block] = blocksFromLines([{ text: "In John 3:16 we read of love.", style: "p" }], en);
  assert.equal(block.kind, "paragraph");
});

test("Portuguese abbreviations win in a Portuguese outline", () => {
  assert.equal(scriptureLine("Jo 3:16", { language: "pt" })?.start, 43003016);
  assert.equal(scriptureLine("Mc 1:1", { language: "pt" })?.start, 41001001);
});

// The owner's review (21 Nov 2026): a labelled NIV quotation in a Markdown
// quote was kept as a plain quote and its words published.
const quoteOf = (markdown: string) => blocksFromLines(linesFromText(markdown), en);

test("a quote that is a labelled verse goes through the Scripture rules", () => {
  for (const markdown of [
    "> John 3:16 (NIV) For God so loved the world",
    "> John 3:16 NIV For God so loved the world",
    "> John 3:16 (NIV)\n> For God so loved the world",
    "> John 3:16\n> For God so loved the world",
    "> “For God so loved the world” (John 3:16, NIV)",
    "> For God so loved the world\n> — John 3:16 NIV",
    "> For God so loved the world (John 3:16 NIV)",
  ]) {
    const [block, ...rest] = quoteOf(markdown);
    assert.equal(rest.length, 0, markdown);
    assert.equal(block.kind, "scripture", markdown);
    if (block.kind !== "scripture") continue;
    assert.equal(block.ref.start, 43003016, markdown);
    assert.ok(block.ref.quote?.includes("For God so loved the world"), markdown);
  }
  const [labelled] = quoteOf("> John 3:16 (NIV) For God so loved the world");
  assert.equal(labelled.kind === "scripture" && labelled.ref.label, "NIV");
});

test("lists and headings that quote a verse become Scripture; bare references stay", () => {
  const blocks = quoteOf("- Rest\n- John 3:16 (NIV) “For God so loved the world”\n- Trust\n\n## “The Lord is my shepherd” — Psalm 23:1 NIV\n\n## Psalm 23\n\n- Romans 8:28");
  assert.deepEqual(blocks.map((b) => b.kind), ["list", "scripture", "list", "scripture", "heading", "list"]);
  assert.equal(blocks[1].kind === "scripture" && blocks[1].ref.label, "NIV");
  assert.equal(blocks[3].kind === "scripture" && blocks[3].ref.start, 19023001);
  // Every word is still there, whichever side of the reference the quotation was on.
  const source = "- Rest\n- John 3:16 (NIV) “For God so loved the world”\n- Trust\n\n## “The Lord is my shepherd” — Psalm 23:1 NIV\n\n## Psalm 23\n\n- Romans 8:28";
  assert.deepEqual(missingRuns(sourceWords(source), outlineWords(blocks)), []);
});

test("a pastor's own quote stays a quote", () => {
  for (const markdown of ["> Grace is not a reward.", "> “Faith is taking the first step.” — Martin Luther King Jr."]) {
    assert.deepEqual(quoteOf(markdown).map((b) => b.kind), ["quote"], markdown);
  }
});

test("anything that may quote Scripture but isn't clearly a verse goes on the review list", () => {
  const may = (block: Parameters<typeof mayQuoteScripture>[0]) => mayQuoteScripture(block, en);
  assert.ok(may({ id: "a", kind: "quote", text: "As Jesus said in John 3:16, God so loved the world." }));
  assert.ok(may({ id: "b", kind: "quote", text: "For God so loved the world. (NIV)" }));
  assert.ok(may({ id: "c", kind: "paragraph", text: "Jesus said “I am the good shepherd” in John 10:11." }));
  assert.ok(may({ id: "d", kind: "list", items: ["Rest", "In John 10:11 (ESV) he says he is the good shepherd"], ordered: false }));
  assert.ok(may({ id: "e", kind: "heading", text: "The NIV of John 3:16", level: 2 }));
  assert.ok(!may({ id: "f", kind: "paragraph", text: "In John 3:16 we read of love." }));
  assert.ok(!may({ id: "g", kind: "quote", text: "Grace is not a reward." }));
  assert.ok(!may({ id: "h", kind: "paragraph", text: "“Faith is taking the first step,” he said." }));
  assert.ok(!may({ id: "i", kind: "scripture", ref: { raw: "John 3:16", start: 43003016, end: 43003016, status: "verified", label: "NIV", quote: "For God" } }));
});

test("a possible quotation is a review item until it is made Scripture or answered", () => {
  const source = "> As John 10:11 (ESV) puts it, he is the good shepherd\n\nAmen.";
  const blocks = blocksFromLines(linesFromText(source), en);
  const items = reviewItems(source, blocks, [], en).filter((i) => i.kind === "quotation");
  assert.equal(items.length, 1);
  assert.equal(stillOpen(items, blocks).length, 1);
  assert.ok(!reviewDone(stillOpen(items, blocks), {}));
  assert.ok(reviewDone(stillOpen(items, blocks), { [items[0].key]: "kept" }));
  const fixed = blocks.map((b) => (b.kind === "quote" ? { id: b.id, kind: "scripture" as const, ref: { raw: "John 10:11", start: 43010011, end: 43010011, status: "verified" as const, label: "ESV", quote: null } } : b));
  assert.equal(stillOpen(items, fixed).length, 0);
});

// The owner's review (21 Nov 2026): appending an import replaced the earlier checklist.
test("adding an import keeps the earlier review items and answers", () => {
  const first = reviewItems("Grace abounds.", [], [], en);
  const earlier = { items: [...first, { key: "quotation:q", kind: "quotation" as const, blockId: "q", text: "x" }], decisions: { "note:comments": "kept" as const } };
  const second = reviewItems("More words.", [], [], en);
  const merged = appendReview(earlier, second, "i2");
  assert.ok(merged);
  assert.deepEqual(merged.items.slice(0, earlier.items.length), earlier.items);
  assert.deepEqual(merged.decisions, earlier.decisions);
  assert.ok(merged.items.slice(earlier.items.length).every((i) => i.key.startsWith("i2:")));
  // An earlier answer never covers a new item with the same name.
  assert.ok(merged.items.some((i) => i.key === "i2:note:comments") && merged.decisions["i2:note:comments"] === undefined);
  assert.equal(appendReview(null, [], "i3"), null);
});

// A church's report (30 Nov 2026): sermon notes pasted from Gemini in
// Portuguese listed their passages as "Reference – what it's about". The
// first words after the dash were read as a Bible's name, no passage
// opened, and "Make it a Scripture reference" swallowed every other verse.
const verses = [
  "Salmos 90:9–12 – Aborda como os dias passam como um murmúrio, chegando a 70 ou 80 anos marcados por canseira e sofrimento.",
  "Mateus 6:34 – Mencionado ao tratar de não se preocupar com o dia de amanhã, pois a cada dia basta o seu mal (\"Basta cada dia o seu mal\").",
  "Eclesiastes 3:1 – Destaca que há uma ocasião certa e um tempo para cada propósito debaixo do céu.",
  "Efésios 2:6–7 – Mostra que Deus nos ressuscitou com Cristo.",
  "Isaías 6:1–3 – Citado para ilustrar a atmosfera eterna ao redor do trono, onde serafins proclamam \"Santo, santo, santo\".",
  "Efésios 2:1–2 – Contrasta o estado anterior de morte em transgressões e pecados.",
  "João 5:24 – A afirmação de Jesus de que quem ouve a sua palavra tem a vida eterna.",
  "João 14:6 – Mencionado ao destacar que Jesus é o caminho, a verdade e a vida.",
  "2 Pedro 3:8 – Lembra que, para o Senhor, um dia é como mil anos.",
];
const verseIDs = [
  [19090009, 19090012], [40006034, 40006034], [21003001, 21003001], [49002006, 49002007], [23006001, 23006003],
  [49002001, 49002002], [43005024, 43005024], [43014006, 43014006], [61003008, 61003008],
];
const pt = { language: "pt" } as const;
const header = "O Tempo Não É Senhor Daqueles Que Desfrutam a Eternidade\nPrincipais Pontos Abordados\nTempo Terreno vs. Ansiedade: As pessoas estão vivendo em um ritmo acelerado.\nVersículos Bíblicos Utilizados";

for (const [shape, source] of [
  ["plain lines, no blank lines", `${header}\n${verses.join("\n")}`],
  ["a bulleted list", `${header}\n\n${verses.map((v) => `    * ${v}`).join("\n")}`],
]) {
  test(`Portuguese "Reference – note" lines become passages (${shape})`, () => {
    const blocks = blocksFromLines(linesFromText(source), pt);
    const passages = blocks.filter((b) => b.kind === "scripture");
    assert.deepEqual(passages.map((b) => b.kind === "scripture" && [b.ref.start, b.ref.end]), verseIDs);
    for (const b of passages) {
      if (b.kind !== "scripture") continue;
      assert.equal(b.ref.status, "verified");
      assert.equal(b.ref.label, null, b.ref.raw);
      assert.equal(b.ref.quote, null, b.ref.raw);
    }
    // Each note stays the pastor's words, right after its passage, and nothing is lost.
    const first = blocks.findIndex((b) => b.kind === "scripture");
    assert.deepEqual(blocks[first + 1], { id: blocks[first + 1].id, kind: "paragraph", text: verses[0].split(" – ")[1] });
    assert.deepEqual(missingRuns(sourceWords(source), outlineWords(blocks)), []);
    // Notes that quote something after a passage are still checked.
    const quotations = reviewItems(source, blocks, [], pt).filter((i) => i.kind === "quotation");
    assert.equal(quotations.length, 2);
    assert.ok(quotations[0].kind === "quotation" && quotations[0].text.includes("Basta cada dia"));
  });
}

test("Spanish and English notes after a dash work the same way; a translation after a dash is still a label", () => {
  const es = { language: "es" } as const;
  const juan = referenceWithNote("Juan 3:16 — Dios amó tanto al mundo", es);
  assert.equal(juan?.ref.start, 43003016);
  assert.equal(juan?.note, "Dios amó tanto al mundo");
  const john = referenceWithNote("John 3:16-18 (NIV) - God's love for the world", en);
  assert.deepEqual([john?.ref.start, john?.ref.end, john?.ref.label], [43003016, 43003018, "NIV"]);
  assert.equal(referenceWithNote("Juan 3:16 – RVR1960", es), null);
  assert.equal(scriptureLine("Juan 3:16 – RVR1960", es)?.label, "RVR1960");
  assert.equal(scriptureLine("Juan 3:16 - Reina Valera 1960", es)?.label, "Reina Valera 1960");
  assert.equal(scriptureLine("Salmos 90:9–12 – Aborda como os dias passam", pt), null);
  // Not references: an outline's parts and chapters, or a verse that doesn't exist.
  assert.equal(referenceWithNote("Parte 1 – Introdução", pt), null);
  assert.equal(referenceWithNote("Capítulo 3 – O tempo", pt), null);
  assert.equal(referenceWithNote("João 3:99 – nada", pt), null);
  // A quotation after the dash is a quotation.
  assert.equal(scriptureLine("John 3:16 – “For God so loved the world”", en)?.quote, "“For God so loved the world”");
});

test("Make it a Scripture reference splits a list of passages instead of swallowing them", () => {
  const list = { id: "l", kind: "list" as const, items: verses.slice(0, 3), ordered: false };
  const out = scriptureBlocks(list, pt);
  assert.ok(out);
  assert.equal(out[0].id, "l");
  assert.deepEqual(out.map((b) => b.kind), ["scripture", "paragraph", "scripture", "paragraph", "scripture", "paragraph"]);
  assert.deepEqual(missingRuns(list.items.flatMap((i) => sourceWords(i)), outlineWords(out)), []);
  assert.equal(scriptureBlocks({ id: "p", kind: "paragraph", text: "Grace is enough" }, en), null);
});

// The same church's second paste (30 Nov 2026): copied as plain text, with
// no blank lines, the title, headings and the verses on lines of their own
// all ran into one paragraph.
const plainPaste = [
  "Título",
  "O Tempo Não É Senhor Daqueles Que Desfrutam a Eternidade",
  "Principais Pontos Abordados",
  "Tempo Terreno vs. Ansiedade: As pessoas estão vivendo em um ritmo acelerado, sentindo ansiedade pelo tempo que passou.",
  "Contar os Dias com Sabedoria: Em vez de se preocupar com o amanhã, o chamado é para valorizar e viver o dia de hoje.",
  "Versículos Bíblicos Utilizados",
  "Salmos 90:9–12",
  "Mateus 6:34",
  "Eclesiastes 3:1",
  "Efésios 2:6–7",
  "Isaías 6:1–3",
  "Efésios 2:1–2",
  "João 5:24",
  "João 14:6",
  "2 Pedro 3:8",
].join("\n");

test("plain text with no blank lines: one block per line, short title lines as headings, verse lines as passages", () => {
  const blocks = blocksFromLines(linesFromText(plainPaste), pt);
  assert.deepEqual(
    blocks.map((b) => (b.kind === "scripture" ? `scripture ${b.ref.start}` : b.kind === "heading" ? `heading ${b.text}` : b.kind)),
    [
      "heading Título",
      "heading O Tempo Não É Senhor Daqueles Que Desfrutam a Eternidade",
      "heading Principais Pontos Abordados",
      "paragraph",
      "paragraph",
      "heading Versículos Bíblicos Utilizados",
      ...verseIDs.map(([start]) => `scripture ${start}`),
    ],
  );
  assert.deepEqual(missingRuns(sourceWords(plainPaste), outlineWords(blocks)), []);
  // A blank line anywhere means the writer set paragraphs apart: lines in a paragraph stay together, as before.
  assert.deepEqual(linesFromText("Come to me.\nAll of you.\n\nAmen").map((l) => l.style), ["p", "p"]);
});

test("formatted text pasted from Gemini keeps its headings and lists", () => {
  const html = `<meta charset="utf-8"><!--StartFragment--><h1>O Tempo Não É Senhor</h1>
    <h2>Principais Pontos Abordados</h2>
    <ul><li><p><strong>Tempo Terreno vs. Ansiedade:</strong> As pessoas estão vivendo
    em um ritmo acelerado.</p></li><li><p><strong>Contar os Dias:</strong> O chamado é para viver o dia de hoje.</p></li></ul>
    <p><b>Versículos Bíblicos Utilizados</b></p>
    <ul><li><p><strong>Salmos 90:9–12</strong> – Aborda como os dias passam.</p></li><li><p><strong>João 5:24</strong></p></li></ul><!--EndFragment-->`;
  const markdown = markdownFromPastedHtml(html);
  assert.equal(
    markdown,
    "# O Tempo Não É Senhor\n\n## Principais Pontos Abordados\n\n- **Tempo Terreno vs. Ansiedade:** As pessoas estão vivendo em um ritmo acelerado.\n- **Contar os Dias:** O chamado é para viver o dia de hoje.\n\n### Versículos Bíblicos Utilizados\n\n- **Salmos 90:9–12** – Aborda como os dias passam.\n- **João 5:24**",
  );
  const blocks = blocksFromLines(linesFromText(markdown ?? ""), pt);
  assert.deepEqual(blocks.map((b) => b.kind), ["heading", "heading", "list", "heading", "scripture", "paragraph", "list"]);
  // The bold labels stay bold; references in bold still open passages, without the marks.
  assert.equal(blocks[2].kind === "list" && blocks[2].items[0], "**Tempo Terreno vs. Ansiedade:** As pessoas estão vivendo em um ritmo acelerado.");
  assert.equal(blocks[4].kind === "scripture" && blocks[4].ref.raw, "Salmos 90:9–12");
  assert.equal(blocks[5].kind === "paragraph" && blocks[5].text, "Aborda como os dias passam.");
  // Italic, underline and Google Docs' styled spans; its "font-weight:normal" wrapper isn't bold.
  assert.equal(
    markdownFromPastedHtml('<b style="font-weight:normal" id="docs-internal-guid-1"><p><span style="font-weight:700">Grace</span> is <em>enough</em> and <u>free</u>, <span style="font-style:italic;text-decoration:underline">always</span>.</p></b>'),
    "**Grace** is *enough* and __free__, __*always*__.",
  );
  // Plain paragraphs only: nothing to keep, so the plain text is pasted.
  assert.equal(markdownFromPastedHtml("<p>Grace is enough.</p><p>Amen.</p>"), null);
});

test("text copied from Apple Notes: no DOCTYPE, bold lines as headings, bold references as passages", () => {
  // Cocoa HTML Writer's shape: a DOCTYPE, a style sheet, one <p> per line, spans, empty lines as <br>.
  const html = `<!DOCTYPE html PUBLIC "-//W3C//DTD HTML 4.01//EN" "http://www.w3.org/TR/html4/strict.dtd">
<html><head><meta http-equiv="Content-Type" content="text/html; charset=UTF-8"><title></title><meta name="Generator" content="Cocoa HTML Writer">
<style type="text/css">p.p1 {margin: 0.0px 0.0px 0.0px 0.0px; font: 13.0px 'Helvetica Neue'} span.s1 {font-kerning: none}</style></head>
<body>
<p class="p1"><b>Título</b></p>
<p class="p1"><span class="s1"><b>O Tempo Não É Senhor Daqueles Que Desfrutam a Eternidade</b></span></p>
<p class="p1"><b>Principais Pontos Abordados</b></p>
<p class="p1"><b>Tempo Terreno vs. Ansiedade:</b> As pessoas estão vivendo em um ritmo acelerado.</p>
<p class="p2"><br></p>
<p class="p1"><b>Versículos Bíblicos Utilizados</b></p>
<p class="p1"><span class="s1"><b>João 14:6</b></span></p>
<p class="p1"><b>2 Pedro 3:8</b></p>
<div><b>Salmos 90:9–12</b></div>
</body></html>`;
  const markdown = markdownFromPastedHtml(html) ?? "";
  assert.ok(!markdown.includes("DOCTYPE") && !markdown.includes("w3.org"), markdown);
  const blocks = blocksFromLines(linesFromText(markdown), pt);
  assert.deepEqual(
    blocks.map((b) => (b.kind === "scripture" ? `scripture ${b.ref.raw}` : b.kind === "heading" ? `heading ${b.text}` : b.kind)),
    [
      "heading Título",
      "heading O Tempo Não É Senhor Daqueles Que Desfrutam a Eternidade",
      "heading Principais Pontos Abordados",
      "paragraph",
      "heading Versículos Bíblicos Utilizados",
      "scripture João 14:6",
      "scripture 2 Pedro 3:8",
      "scripture Salmos 90:9–12",
    ],
  );
});
