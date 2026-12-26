import React from "react";
import type { AppProps } from "../RealWindow";
import { Glass, GlassButton, GlassDivider, Glyph, Toolbar, TOOLBAR, UnderToolbar, usePal } from "../mac";

// Reference.pdf in a document viewer: a page from the middle of a book, a figure and running text with
// a highlighted sentence. The document scrolls under the glass toolbar: the end of the page before lies
// there, the next page begins below. The pages stay white in the dark appearance, as PDFs do.

const SERIF = 'Charter, "Iowan Old Style", Georgia, serif';

/** The highlighted sentence. */
const MARKED = "every glance turns into a search";

const PARAS = [
  "Most people keep one document open while they work in another: a brief beside the draft, a spec beside the code, a recipe beside the shopping list; the reference is read in glances, a few seconds at a time, and it has to be where the eye expects it",
  `When it is buried under the windows opened since, ${MARKED}; nothing is wrong with the windows themselves, what is missing is a place for each of them to go back to`,
  "The figure shows how often a reference was hidden during an ordinary working week; the peaks fall on the days with the most meetings, when windows were opened for a call and never put back",
  "A fixed place changes this: if the reference always sits on the left, the hand and the eye learn where it is, and switching to it costs no more than a glance, and the same holds for the windows grouped beside it",
  "Two rules follow: put each window in its own zone, so that opening a new one never covers an old one, and keep the windows that belong together in one stack, so that the others are a click away rather than a search",
  "The habit takes about a week to form; after that the question of where a window went comes up less and less, because there is only one place it can be",
];

/** How many of them stand above the figure. (Higher up, its red bar lay right behind a word of the film's title.) */
const ABOVE = 4;

/** The last lines of the page before. */
const BEFORE = [
  "The same week, told the other way round: nobody had lost a window; each had been left in a place that was free at that moment, and none of these places meant anything an hour later",
  "What follows is a way to give a window a place that does mean something, and to make going back to it as quick as looking up",
];

/** The next page, as far as a window can show it. */
const NEXT = [
  "Three habits keep a reference in view: giving it a fixed side of the screen, keeping related windows together, and switching between them without moving anything else",
  "The first is the oldest: a desk has a side for the book and a side for the paper, and nobody has to think about which is which",
];

/** A page is laid out 520 pt wide and scaled to fit. */
const PAGE = { w: 520, h: 672, gap: 14 };

export const PdfApp: React.FC<AppProps> = ({ w, focused }) => {
  const pal = usePal();
  const pageW = Math.min(w - 56, 640);
  const k = pageW / PAGE.w;
  const top = TOOLBAR + 18;
  const step = PAGE.h * k + PAGE.gap;
  const at = (n: number): React.CSSProperties => ({ position: "absolute", left: (w - pageW) / 2, top: top + n * step, width: PAGE.w, height: PAGE.h, scale: String(k), transformOrigin: "0 0" });
  const icon = (name: React.ComponentProps<typeof Glyph>["name"]) => <Glyph name={name} size={17} color={pal.text} />;
  const desk = pal.dark ? "#2C2C2E" : "#E4E4E7";
  return (
    <>
      <div style={{ position: "absolute", inset: 0, background: desk, overflow: "hidden" }}>
        <UnderToolbar bg={desk} strip={<PageBefore style={at(-1)} />}>
          <PageBefore style={at(-1)} />
          <Page style={at(0)} number={41}>
            {PARAS.slice(0, ABOVE).map((p, i) => (
              <P key={i} first={i === 0} text={p} />
            ))}
            <Figure />
            {PARAS.slice(ABOVE).map((p, i) => (
              <P key={i} first={i === 0} text={p} />
            ))}
          </Page>
          <Page style={at(1)} number={42}>
            {NEXT.map((p, i) => (
              <P key={i} first={i === 0} text={p} />
            ))}
          </Page>
        </UnderToolbar>
      </div>
      <Toolbar
        focused={focused}
        title="Reference.pdf"
        subtitle="Page 41 of 212"
        left={<GlassButton glyph="sidebar" />}
        right={
          w > 520 ? (
            <>
              <Glass>
                {icon("zoomOut")}
                <GlassDivider />
                {icon("zoomIn")}
              </Glass>
              <Glass>
                {icon("share")}
                {icon("pen")}
              </Glass>
              <GlassButton glyph="search" />
            </>
          ) : (
            <Glass>
              {icon("share")}
              {icon("search")}
            </Glass>
          )
        }
      />
    </>
  );
};

const P: React.FC<{ text: string; first: boolean }> = ({ text, first }) => {
  const [before, after] = text.split(MARKED);
  return (
    <p style={{ margin: "0 0 8px", fontSize: 9.6, lineHeight: 1.5, textAlign: "justify", hyphens: "auto", textIndent: first ? 0 : 14 }}>
      {before}
      {after !== undefined && (
        <>
          <span style={{ background: "rgba(255,214,10,0.45)", borderRadius: 1.5, boxShadow: "0 0 0 1px rgba(255,214,10,0.45)" }}>{MARKED}</span>
          {after}
        </>
      )}
    </p>
  );
};

const SHEET: React.CSSProperties = { background: "#FFFFFF", boxShadow: "0 1px 4px rgba(0,0,0,0.18), 0 0 0 0.5px rgba(0,0,0,0.08)", boxSizing: "border-box", fontFamily: SERIF, color: "#1C1C1E" };

/** A page: the running head, then its text. No headings: these are pages from the middle of a chapter. */
const Page: React.FC<{ style: React.CSSProperties; number: number; children: React.ReactNode }> = ({ style, number, children }) => (
  <div style={{ ...SHEET, padding: "34px 52px", ...style }}>
    <div style={{ display: "flex", justifyContent: "space-between", flexDirection: number % 2 ? "row" : "row-reverse", fontSize: 7.5, color: "#8A8A8E", letterSpacing: "0.02em", marginBottom: 24 }}>
      <span>Working with Windows</span>
      <span>{number}</span>
    </div>
    {children}
  </div>
);

/** The end of page 40, under the toolbar's glass: quiet grey lines. (A colour plate there looked like a stain behind the buttons.) */
const PageBefore: React.FC<{ style: React.CSSProperties }> = ({ style }) => (
  <div style={{ ...SHEET, ...style }}>
    <div style={{ position: "absolute", left: 52, right: 52, bottom: 26 }}>
      {BEFORE.map((p) => (
        <P key={p} first={false} text={p} />
      ))}
    </div>
  </div>
);

const DAYS: [string, number][] = [
  ["Mon", 23],
  ["Tue", 31],
  ["Wed", 27],
  ["Thu", 44],
  ["Fri", 19],
];

const Figure: React.FC = () => {
  const max = 50;
  const H = 148;
  return (
    <div style={{ margin: "0 0 18px" }}>
      <div style={{ position: "relative", height: H + 16, display: "flex", alignItems: "flex-end", gap: 22, padding: "0 10px 16px 30px", borderBottom: "0.75px solid #C7C7CC" }}>
        {[0, 25, 50].map((v) => (
          <div key={v} style={{ position: "absolute", left: 18, right: 0, bottom: 16 + (v / max) * H, borderTop: v ? "0.5px solid #E5E5EA" : undefined, fontSize: 6.5, color: "#8A8A8E", fontFamily: 'system-ui, sans-serif' }}>
            <span style={{ position: "absolute", left: -18, top: -4 }}>{v}</span>
          </div>
        ))}
        {DAYS.map(([d, v]) => (
          <div key={d} style={{ flex: 1, position: "relative", height: (v / max) * H, background: d === "Thu" ? "#C8553D" : "#B9B6AE" }}>
            <div style={{ position: "absolute", top: -11, width: "100%", textAlign: "center", fontSize: 6.5, color: "#5A5A5E", fontFamily: "system-ui, sans-serif" }}>
              <span style={{ background: "#FFFFFF", padding: "0 3px" }}>{v}</span>
            </div>
            <div style={{ position: "absolute", bottom: -13, width: "100%", textAlign: "center", fontSize: 6.8, color: "#5A5A5E", fontFamily: "system-ui, sans-serif" }}>{d}</div>
          </div>
        ))}
      </div>
      <div style={{ fontSize: 7.6, color: "#6C6C70", marginTop: 6, fontStyle: "italic" }}>Figure 3.2: times a reference window was covered, by day, over one working week</div>
    </div>
  );
};
