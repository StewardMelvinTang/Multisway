import React from "react";
import { AbsoluteFill } from "remotion";
import { FONT } from "../theme";
import { clamp, drift, ease, envelope, glide1, glide2, lerp, mixRect, press, S, spr, sprIO, sprTo, tween, type K1, type K2, type Rect } from "../lib/motion";
import { bar, beat, useT } from "../lib/time";
import { stackFrame, zones } from "../lib/layout";
import { Screen } from "../stage/Screen";
import { Window } from "../stage/Window";
import { Pill, TabBar, pillStyleButton, pillTabCenter, tabBarTabCenter } from "../stage/StackBars";
import { Ghost, Pointer, ZoneHighlight } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { PILE, pileOrder } from "./opening";
import { Captions, carry, Device, DESK, DEVICE, H, highlight, KeyCombo, LAYOUT_UNITS, RollLabel, W, ZoneMorph, type Cam, type Pt } from "./kit";

// 0:12–0:56 — one continuous desktop (bars 7–28): layouts, Shift-drag snapping, stacks and the pill,
// the pill/tab bar choice on an isolated panel (Studio 3.0), dragging a tab and cancelling it, and
// the keyboard. The camera glides between features instead of cutting.

export const [L, R] = zones("equalHalves", DESK.w, DESK.h);
export const LT = stackFrame(L, true);
export const RT = stackFrame(R, true);
export const STACK: Kind[] = ["browser", "notes", "terminal"];

export const P = {
  start: bar(7) - 9,
  enter: bar(7) - 6,
  layouts: bar(7),
  snap: bar(9),
  stacks: bar(13),
  iso: bar(18),
  drag: bar(21),
  keys: bar(25),
  end: bar(29),
};

const FULL: Rect = { x: 0, y: -60, w: W, h: H + 120 };
const toComp = (p: Pt, rect: Rect = DEVICE): Pt => ({ x: rect.x + (p.x * rect.w) / DESK.w, y: rect.y + (p.y * rect.h) / DESK.h });

/** First time in [from, to] where pred holds (sampled every half T). */
function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.5) if (pred(t)) return t;
  return to;
}

/** Selected index at time t from [time, index] keys. */
const sel = (t: number, keys: [number, number][]) => keys.filter((k) => t >= k[0]).pop()?.[1] ?? keys[0][1];

/** A stack's visible window: the newly chosen one comes in over the previous one. */
function StackShown({ t, kinds, keys, rect, square, z, focused = true }: { t: number; kinds: Kind[]; keys: [number, number][]; rect: Rect; square: boolean; z: number; focused?: boolean }) {
  const active = keys.filter((k) => t >= k[0]);
  const cur = active.pop() ?? keys[0];
  const prev = active.pop();
  const fade = prev ? tween(t, cur[0], cur[0] + 5, ease.outCubic) : 1;
  const pop = prev ? spr(t, cur[0], S.ui) : 1;
  return (
    <>
      {prev && fade < 1 && prev[1] !== cur[1] && <Window kind={kinds[prev[1]]} rect={rect} z={z} focused={focused} squareTop={square} />}
      <Window kind={kinds[cur[1]]} rect={rect} z={z + 1} opacity={fade} scale={0.985 + 0.015 * pop} focused={focused} squareTop={square} />
    </>
  );
}

const Zone: React.FC<{ rect: Rect; on: number; off: number; t: number; label?: string }> = ({ rect, on, off, t, label }) => {
  const h = highlight(t, on, off);
  if (h.opacity <= 0.001) return null;
  return (
    <div style={{ position: "absolute", inset: 0, zIndex: 2500, scale: String(h.scale), transformOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px` }}>
      <ZoneHighlight rect={rect} opacity={h.opacity} label={label} />
    </div>
  );
};

// ---------------------------------------------------------------- pointer and camera (desk coords)

const nt = pillTabCenter(R, 3, 1, 1);
const t2 = tabBarTabCenter(R, 3, 2);
const b0 = tabBarTabCenter(R, 2, 0);

const PTR: K2[] = [
  [P.layouts + 82, 1180, 860],
  // Each press, drop and click has a key just before and just after it, so the pointer dwells there.
  [P.snap + 13, 300, 111, true],
  [P.snap + 19, 300, 111, true],
  [P.snap + 40, 330, 210],
  [P.snap + 58, 360, 300, true],
  [P.snap + 65, 360, 300, true],
  [P.snap + 93, 980, 165, true],
  [P.snap + 99, 980, 165, true],
  [P.snap + 124, 1020, 250],
  [P.snap + 145, 1050, 300, true],
  [P.snap + 155, 1050, 300, true],
  [P.snap + 192, 1100, 600, true],
  [P.stacks + 31, 1060, 245, true],
  [P.stacks + 38, 1060, 245, true],
  [P.stacks + 51, 1072, 300],
  [P.stacks + 57, 1080, 330, true],
  [P.stacks + 63, 1080, 330, true],
  [P.stacks + 84, 480, 445, true],
  [P.stacks + 90, 480, 445, true],
  [P.stacks + 106, 760, 400],
  [P.stacks + 116, 1000, 330, true],
  [P.stacks + 123, 1000, 330, true],
  [P.stacks + 145, 1080, 74],
  [P.stacks + 155, 1080, 50, true],
  [P.stacks + 174, nt.x - 6, nt.y + 4, true],
  [P.stacks + 184, nt.x - 6, nt.y + 4, true],
  [P.stacks + 203, 1080, 500, true],
  [P.iso - 1, 1080, 520, true],
];
const GRAB = { pdf: P.snap + 16, pdfDrop: bar(10) + 2, br: P.snap + 96, brDrop: beat(42) + 2, notes: P.stacks + 35, notesDrop: bar(14), term: P.stacks + 87, termDrop: bar(15), click: bar(16), e1: beat(62), e2: bar(17) + 2 };

const PTR2: K2[] = [
  [P.drag, 1080, 500, true],
  [P.drag + 26, t2.x - 20, t2.y + 3, true],
  [P.drag + 33, t2.x - 20, t2.y + 3, true],
  [P.drag + 57, 760, 140],
  [P.drag + 82, 360, 300, true],
  [P.drag + 93, 360, 300, true],
  [P.drag + 120, 640, 420],
  [P.drag + 135, b0.x - 20, b0.y + 3, true],
  [P.drag + 142, b0.x - 20, b0.y + 3, true],
  [P.drag + 166, 640, 200],
  [P.drag + 180, 400, 330, true],
  [P.drag + 200, b0.x - 20, b0.y + 4, true],
  [P.drag + 213, b0.x - 20, b0.y + 4, true],
  [P.drag + 236, 1080, 560, true],
];
const D = { press: P.drag + 30, lift: P.drag + 36, drop: bar(23) - 30, cPress: P.drag + 139, cLift: P.drag + 145, release: bar(24) + 30 };

const CAM: K1[] = [
  [P.start, 1],
  [P.snap, 1],
  [P.snap + 20, 1.06],
  [P.snap + 150, 1.06],
  [P.stacks + 10, 1],
  [P.stacks + 130, 1],
  [P.stacks + 158, 1.55],
  [P.stacks + 246, 1.55],
  [P.stacks + 284, 1],
];
// Targets stay inside what each zoom can reach (Screen clamps the view to the desk), so the camera
// never runs into the clamp mid-pan.
const CAMX: K1[] = [
  [P.start, 720],
  [P.snap + 20, 690],
  [P.snap + 80, 720],
  [P.snap + 150, 750],
  [P.stacks + 10, 720],
  [P.stacks + 158, 970],
  [P.stacks + 246, 970],
  [P.stacks + 284, 720],
];
const CAMY: K1[] = [
  [P.start, 450],
  [P.snap + 20, 432],
  [P.snap + 150, 440],
  [P.stacks + 10, 450],
  [P.stacks + 158, 295],
  [P.stacks + 246, 295],
  [P.stacks + 284, 450],
];
const CAM2: K1[] = [
  [P.drag, 1],
  [P.drag + 20, 1.1],
  [P.drag + 220, 1.1],
  [P.keys, 1],
  [P.keys + 8, 1],
  [P.keys + 24, 1.45],
  [P.keys + 90, 1.45],
  [P.keys + 112, 1],
];
const CAM2X: K1[] = [
  [P.drag, 720],
  [P.drag + 20, 700],
  [P.drag + 220, 740],
  [P.keys, 720],
  [P.keys + 24, 935],
  [P.keys + 90, 935],
  [P.keys + 112, 720],
];
const CAM2Y: K1[] = [
  [P.drag, 450],
  [P.drag + 20, 415],
  [P.drag + 220, 425],
  [P.keys, 450],
  [P.keys + 24, 315],
  [P.keys + 90, 315],
  [P.keys + 112, 450],
];

const camAt = (t: number): Cam =>
  t < P.drag
    ? { zoom: glide1(t, CAM) + 0.016, x: glide1(t, CAMX) + drift(t, 1) * 9, y: glide1(t, CAMY) + drift(t, 4) * 5 }
    : { zoom: glide1(t, CAM2) + 0.016, x: glide1(t, CAM2X) + drift(t, 1) * 9, y: glide1(t, CAM2Y) + drift(t, 4) * 5 };

// ---------------------------------------------------------------- A + B: layouts, then Shift-drag snapping

const SnapDesk: React.FC<{ t: number }> = ({ t }) => {
  const ptr = (time: number) => glide2(time, PTR);
  const p = ptr(t);
  const pdf = carry(t, PILE[0].rect, ptr, GRAB.pdf, GRAB.pdfDrop, L);
  const br = carry(t, PILE[1].rect, ptr, GRAB.br, GRAB.brDrop, R);
  const base = pileOrder(1e9); // [pdf, notes, terminal, browser]
  const zOf = (i: number) => {
    const order = [...base];
    const raise = (k: number) => {
      order.splice(order.indexOf(k), 1);
      order.push(k);
    };
    if (t >= GRAB.pdf) raise(0);
    if (t >= GRAB.br) raise(1);
    return 10 + order.indexOf(i);
  };
  const dimV = envelope(t, P.layouts + 2, P.snap - 14, 14, 14) * 0.62;
  const focusIdx = t >= GRAB.br ? 1 : t >= GRAB.pdf ? 0 : 1;
  return (
    <>
      {t >= GRAB.pdf && t < GRAB.pdf + 4 && <Window kind="pdf" rect={pdf.rect} z={10} lift={pdf.lift} tilt={pdf.tilt} />}
      <Window kind="pdf" rect={pdf.rect} z={zOf(0)} lift={pdf.lift} tilt={pdf.tilt} focused={focusIdx === 0} opacity={t >= GRAB.pdf ? tween(t, GRAB.pdf, GRAB.pdf + 4, ease.outCubic) : 1} />
      {t >= GRAB.br && t < GRAB.br + 4 && <Window kind="browser" rect={br.rect} z={12} lift={br.lift} tilt={br.tilt} />}
      <Window kind="browser" rect={br.rect} z={zOf(1)} lift={br.lift} tilt={br.tilt} focused={focusIdx === 1} opacity={t >= GRAB.br ? tween(t, GRAB.br, GRAB.br + 4, ease.outCubic) : 1} />
      <Window kind="notes" rect={PILE[2].rect} z={zOf(2)} />
      <Window kind="terminal" rect={PILE[3].rect} z={zOf(3)} />
      {dimV > 0 && <div style={{ position: "absolute", inset: 0, background: `rgba(6,10,18,${dimV})`, zIndex: 800 }} />}
      {t < P.snap + 10 && <ZoneMorph t={t} at={P.layouts} every={15} area={{ x: 0, y: 24, w: DESK.w, h: DESK.h - 24 }} opacity={envelope(t, P.layouts + 2, P.snap - 10, 12, 14)} />}
      <Zone t={t} rect={L} on={GRAB.pdf + 8} off={GRAB.pdfDrop} label="Left Zone" />
      <Zone t={t} rect={R} on={GRAB.br + 8} off={GRAB.brDrop} label="Right Zone" />
      {t > P.layouts + 82 && <Pointer x={p.x} y={p.y} opacity={tween(t, P.layouts + 82, P.layouts + 92)} pressed={Math.max(press(t, GRAB.pdf, GRAB.pdfDrop), press(t, GRAB.br, GRAB.brDrop))} />}
    </>
  );
};

// ---------------------------------------------------------------- C: stacks and the pill

const STACK_KEYS: [number, number][] = [
  [0, 0],
  [GRAB.notesDrop, 1],
  [GRAB.termDrop, 2],
  [GRAB.click, 1],
  [GRAB.e1, 2],
  [GRAB.e2, 0],
];

const StacksDesk: React.FC<{ t: number }> = ({ t }) => {
  const ptr = (time: number) => glide2(time, PTR);
  const p = ptr(t);
  const notes = carry(t, PILE[2].rect, ptr, GRAB.notes, GRAB.notesDrop, R);
  const term = carry(t, PILE[3].rect, ptr, GRAB.term, GRAB.termDrop, R);
  const members = t >= GRAB.termDrop ? 3 : t >= GRAB.notesDrop ? 2 : 1;
  const pillIn = spr(t, GRAB.notesDrop, S.pop);
  const count = members < 3 ? 2 : lerp(2, 3, spr(t, GRAB.termDrop, S.ui));
  const expansion = sprIO(t, P.stacks + 151, P.stacks + 198, S.ui, S.ui);
  const hover = t > P.stacks + 165 && t < P.stacks + 190 ? 1 : null;
  const crossL = when(GRAB.term, GRAB.termDrop, (k) => ptr(k).x > 720);
  return (
    <>
      {/* The snap scene ends with notes, terminal, the PDF and the browser in that order, back to front. */}
      <Window kind="pdf" rect={L} z={12} />
      {t < GRAB.notesDrop ? <Window kind="browser" rect={R} z={13} /> : <StackShown t={t} kinds={STACK} keys={STACK_KEYS} rect={R} square={false} z={13} />}
      {t >= GRAB.notes && t < GRAB.notes + 4 && <Window kind="notes" rect={notes.rect} z={10} lift={notes.lift} tilt={notes.tilt} />}
      {t >= GRAB.term && t < GRAB.term + 4 && <Window kind="terminal" rect={term.rect} z={11} lift={term.lift} tilt={term.tilt} />}
      {t < GRAB.notesDrop + 10 && <Window kind="notes" rect={notes.rect} z={t >= GRAB.notes ? 30 : 10} lift={notes.lift} tilt={notes.tilt} focused={t >= GRAB.notes} opacity={t < GRAB.notes ? 1 : t < GRAB.notesDrop ? tween(t, GRAB.notes, GRAB.notes + 4, ease.outCubic) : 1 - tween(t, GRAB.notesDrop + 4, GRAB.notesDrop + 10)} />}
      {t < GRAB.termDrop + 10 && <Window kind="terminal" rect={term.rect} z={t >= GRAB.term ? 31 : 11} lift={term.lift} tilt={term.tilt} focused={t >= GRAB.term} opacity={t < GRAB.term ? 1 : t < GRAB.termDrop ? tween(t, GRAB.term, GRAB.term + 4, ease.outCubic) : 1 - tween(t, GRAB.termDrop + 4, GRAB.termDrop + 10)} />}
      {t >= GRAB.notesDrop && (
        <div style={{ position: "absolute", inset: 0, zIndex: 40, scale: String(0.7 + 0.3 * clamp(pillIn, 0, 1.08)), transformOrigin: `${R.x + R.w / 2}px ${R.y + 24}px`, opacity: clamp(pillIn * 2) }}>
          <Pill
            zone={R}
            tabs={STACK.slice(0, members)}
            count={count}
            lastTabOpacity={members === 3 ? clamp(spr(t, GRAB.termDrop + 2, S.ui) * 1.4) : 1}
            selected={sprTo(t, STACK_KEYS, S.ui)}
            expansion={expansion}
            z={40}
            hover={hover}
            closeOpacity={hover !== null ? tween(t, P.stacks + 165, P.stacks + 170) : 0}
          />
        </div>
      )}
      <Zone t={t} rect={R} on={GRAB.notes + 6} off={GRAB.notesDrop} label="Right Zone" />
      <Zone t={t} rect={L} on={GRAB.term + 4} off={crossL} label="Left Zone" />
      <Zone t={t} rect={R} on={crossL} off={GRAB.termDrop} label="Right Zone" />
      <Pointer x={p.x} y={p.y} clicks={[GRAB.click]} pressed={Math.max(press(t, GRAB.notes, GRAB.notesDrop), press(t, GRAB.term, GRAB.termDrop), press(t, GRAB.click, GRAB.click + 4))} />
    </>
  );
};

// ---------------------------------------------------------------- D: pill or tab bar, isolated

const PANEL: Rect = { x: 500, y: 330, w: 920, h: 440 };
const ZONE: Rect = { x: 0, y: 0, w: 440, h: 210 };
const ZS = 2;
const ISO = { shrink: P.iso + 2, content: P.iso + 20, expand: P.iso + 38, style: bar(19), term: beat(74), notes: bar(20), out: P.drag - 42, grow: P.drag - 34 };
const ISO_KEYS: [number, number][] = [
  [0, 0],
  [ISO.term, 2],
  [ISO.notes, 1],
];

const Isolation: React.FC<{ t: number }> = ({ t }) => {
  const shrink = spr(t, ISO.shrink, S.glide);
  const grow = spr(t, ISO.grow, S.glide);
  const frame = t < ISO.grow ? mixRect(DEVICE, PANEL, shrink) : mixRect(PANEL, DEVICE, grow);
  const deskOpacity = t < ISO.grow ? 1 - clamp(shrink * 1.4) : clamp(grow * 1.6 - 0.3);
  const glow = t < ISO.grow ? shrink : 1 - grow;
  const contentIn = spr(t, ISO.content, S.ui);
  const contentOut = tween(t, ISO.out, ISO.out + 10, ease.inOutCubic);
  const content = clamp(contentIn) * (1 - contentOut);
  const ox = PANEL.x + (PANEL.w - ZONE.w * ZS) / 2;
  const oy = PANEL.y + 40;
  const c = (q: Pt) => ({ x: ox + q.x * ZS, y: oy + q.y * ZS });
  const style = c(pillStyleButton(ZONE, 3));
  const pillC = c(pillTabCenter(ZONE, 3, 1, 0));
  const tNotes = c(tabBarTabCenter(ZONE, 3, 1));
  const tTerm = c(tabBarTabCenter(ZONE, 3, 2));
  const inFrom = toComp({ x: 1080, y: 520 });
  const outTo = toComp({ x: 1080, y: 500 });
  const p = glide2(t, [
    [P.iso, inFrom.x, inFrom.y, true],
    [ISO.expand - 4, pillC.x + 30, pillC.y + 50],
    [ISO.expand + 10, style.x - 80, style.y + 26],
    [ISO.style - 6, style.x, style.y + 4, true],
    [ISO.style + 8, style.x, style.y + 4, true],
    [ISO.term - 10, tNotes.x - 40, tNotes.y + 8],
    [ISO.term - 4, tTerm.x - 40, tTerm.y + 8, true],
    [ISO.term + 8, tTerm.x - 40, tTerm.y + 8, true],
    [ISO.notes - 6, tNotes.x - 40, tNotes.y + 8, true],
    [ISO.notes + 10, tNotes.x - 40, tNotes.y + 8, true],
    [P.drag - 2, outTo.x, outTo.y, true],
  ]);
  const expansion = t < ISO.style ? spr(t, ISO.expand, S.ui) : 1 - spr(t, ISO.style, S.snap);
  const morph = spr(t, ISO.style + 2, S.ui);
  const winRect = mixRect(ZONE, stackFrame(ZONE, true), morph);
  const hover = t >= ISO.term - 12 && t < ISO.term - 4 ? 1 : t >= ISO.term - 4 && t < ISO.notes - 8 ? 2 : t >= ISO.notes - 8 && t < ISO.notes + 20 ? 1 : null;
  const hoverAt = hover === 2 ? ISO.term - 4 : hover === 1 && t < ISO.term ? ISO.term - 12 : ISO.notes - 8;
  const deskTabBar = t >= ISO.grow;
  const ptrSize = lerp(DEVICE.w / DESK.w, 1.3, Math.min(spr(t, P.iso + 6, S.soft), 1 - spr(t, ISO.grow, S.soft)));
  return (
    <AbsoluteFill>
      <div
        style={{
          position: "absolute",
          left: frame.x,
          top: frame.y,
          width: frame.w,
          height: frame.h,
          borderRadius: 18 + 8 * glow,
          overflow: "hidden",
          background: "#0B111C",
          boxShadow: [
            "0 0 0 1px rgba(255,255,255,0.12)",
            `0 0 ${90 * glow}px ${12 * glow}px rgba(106,155,242,${0.34 * glow})`,
            `0 0 ${220 * glow}px ${34 * glow}px rgba(61,112,214,${0.22 * glow})`,
            "0 40px 120px rgba(0,0,0,0.6)",
          ].join(","),
        }}
      >
        <div style={{ position: "absolute", left: DEVICE.x - frame.x, top: DEVICE.y - frame.y, width: DEVICE.w, height: DEVICE.h, opacity: deskOpacity }}>
          <Screen w={DESK.w} h={DESK.h} scale={DEVICE.w / DESK.w} app={deskTabBar ? "Notes" : "Browser"} camera={camAt(t)}>
            <Window kind="pdf" rect={L} z={10} />
            <Window kind={deskTabBar ? "notes" : "browser"} rect={deskTabBar ? RT : R} z={11} focused squareTop={deskTabBar} />
            {deskTabBar ? <TabBar zone={R} tabs={STACK} selected={1} z={12} /> : <Pill zone={R} tabs={STACK} selected={0} expansion={0} z={12} />}
          </Screen>
        </div>
        <div style={{ position: "absolute", left: ox - frame.x, top: oy - frame.y, width: ZONE.w, height: ZONE.h, scale: String(ZS), transformOrigin: "0 0", opacity: content, filter: content < 0.98 ? `blur(${(1 - content) * 6}px)` : undefined }}>
          <StackShown t={t} kinds={STACK} keys={ISO_KEYS} rect={winRect} square={morph > 0.5} z={1} />
          {morph < 0.999 && (
            <div style={{ opacity: 1 - clamp(morph * 1.6), filter: morph > 0.02 ? `blur(${morph * 3}px)` : undefined }}>
              <Pill zone={ZONE} tabs={STACK} selected={0} expansion={expansion} z={5} styleHover={t >= ISO.style - 8 && t < ISO.style + 2} />
            </div>
          )}
          {morph > 0.001 && (
            <div style={{ opacity: clamp(morph * 1.4 - 0.2), translate: `0px ${(1 - clamp(morph)) * -6}px` }}>
              <TabBar zone={ZONE} tabs={STACK} selected={sprTo(t, ISO_KEYS, S.ui)} z={6} hover={hover} closeOpacity={hover !== null ? tween(t, hoverAt, hoverAt + 5) : 0} />
            </div>
          )}
        </div>
      </div>
      <div style={{ position: "absolute", left: 0, top: 0, scale: String(ptrSize), transformOrigin: `${p.x}px ${p.y}px` }}>
        <Pointer x={p.x} y={p.y} clicks={[ISO.style, ISO.term, ISO.notes]} pressed={Math.max(...[ISO.style, ISO.term, ISO.notes].map((k) => press(t, k, k + 4)))} />
      </div>
    </AbsoluteFill>
  );
};

// ---------------------------------------------------------------- E: drag a tab, and cancel

const R3: Kind[] = ["browser", "notes", "terminal"];
const R2: Kind[] = ["browser", "notes"];

const DragDesk: React.FC<{ t: number }> = ({ t }) => {
  const ptr = (time: number) => glide2(time, PTR2);
  const p = ptr(t);
  const joined = t >= D.drop;
  const j = spr(t, D.drop, S.soft);
  const crossOut1 = when(D.lift, D.drop, (k) => ptr(k).x < 720);
  const crossOut2 = when(D.cLift, D.release, (k) => ptr(k).x < 720);
  const crossBack2 = when(crossOut2 + 2, D.release, (k) => ptr(k).x > 720);
  const lift1 = t >= D.lift && t < D.drop ? spr(t, D.lift, S.ui) : 0;
  const lift2 = t >= D.cLift && t < D.release ? spr(t, D.cLift, S.ui) : 0;
  const ret = t >= D.release ? spr(t, D.release, S.ui) : 0;
  const retFrom = ptr(D.release);
  const ghost2 = t < D.release ? p : { x: lerp(retFrom.x, b0.x - 50, ret), y: lerp(retFrom.y, b0.y, ret) };
  const titleOp = (a: number, b: number) => envelope(t, a, b, 5, 5);
  const showGhost1 = t >= D.lift && t < D.drop + 7;
  const showGhost2 = t >= D.cLift && t < D.release + 10;
  return (
    <>
      <Window kind="pdf" rect={joined ? mixRect(L, LT, j) : L} z={10} opacity={joined ? 1 - tween(t, D.drop + 2, D.drop + 9) : 1} />
      {joined && <Window kind="terminal" rect={LT} z={11} opacity={clamp(j * 1.6)} scale={0.97 + 0.03 * j} focused />}
      {joined && (
        <div style={{ opacity: clamp(j * 1.5), translate: `0px ${(1 - j) * -10}px` }}>
          <TabBar zone={L} tabs={["pdf", "terminal"]} selected={1} z={12} />
        </div>
      )}
      <Window kind="notes" rect={RT} z={20} focused={!joined} squareTop />
      {(t < D.drop + 9) && (
        <div style={{ opacity: joined ? 1 - tween(t, D.drop, D.drop + 9) : 1 }}>
          <TabBar zone={R} tabs={R3} selected={1} z={30} lifted={t >= D.lift && t < D.drop ? 2 : null} hover={t >= D.press - 8 && t < D.lift ? 2 : null} closeOpacity={t >= D.press - 8 && t < D.lift ? tween(t, D.press - 8, D.press - 3) : 0} />
        </div>
      )}
      {joined && (
        <div style={{ opacity: tween(t, D.drop, D.drop + 9) }}>
          <TabBar zone={R} tabs={R2} selected={1} z={31} lifted={(t >= D.cLift && t < D.release) || (ret > 0 && ret < 0.9) ? 0 : null} />
        </div>
      )}
      <Zone t={t} rect={L} on={crossOut1} off={D.drop} label="Left Zone" />
      <Zone t={t} rect={L} on={crossOut2} off={crossBack2} label="Left Zone" />
      {showGhost1 && <Ghost x={p.x} y={p.y} kind="terminal" lift={lift1 || 1} titleOpacity={titleOp(crossOut1, D.drop)} opacity={t < D.drop ? clamp(lift1 * 2) : 1 - tween(t, D.drop, D.drop + 7)} />}
      {showGhost2 && <Ghost x={ghost2.x} y={ghost2.y} kind="browser" lift={t < D.release ? lift2 : 1 - ret} titleOpacity={titleOp(crossOut2, crossBack2)} opacity={t < D.release ? clamp(lift2 * 2) : 1 - tween(t, D.release + 3, D.release + 10)} />}
      <Pointer x={p.x} y={p.y} pressed={Math.max(press(t, D.press, D.drop), press(t, D.cPress, D.release))} />
    </>
  );
};

// ---------------------------------------------------------------- F: the keyboard

const K = { picker: P.keys + 15, close: beat(102), typing: [P.keys + 46, P.keys + 52, P.keys + 58], left: bar(27), right: bar(28) };

export const KeysDesk: React.FC<{ t: number }> = ({ t }) => {
  // Right stack [browser, notes], notes selected: the picker chooses the browser (by typing "Doc").
  // ⌃⌥← sends the browser into the left stack (it becomes that stack's selection) and leaves notes
  // alone on the right; ⌃⌥→ brings it back. When the browser leaves the left stack, the next window
  // there takes its place: the reference (WindowStacks.remove and the .gap cursor).
  const rKeys: [number, number][] = [
    [0, 1],
    [K.close, 0],
  ];
  const phase = t < K.left ? 0 : t < K.right ? 1 : 2;
  const mv = spr(t, K.left, S.soft);
  const mb = spr(t, K.right, S.soft);
  const browserRect = phase === 1 ? mixRect(RT, LT, mv) : mixRect(LT, RT, mb);
  const notesRect = phase === 1 ? mixRect(RT, R, mv) : mixRect(R, RT, mb);
  const filter = t >= K.typing[2] ? "Doc" : t >= K.typing[1] ? "Do" : t >= K.typing[0] ? "D" : "";
  const pickerOn = t >= K.picker && t < K.close;
  const x1 = tween(t, K.left, K.left + 9);
  const x2 = tween(t, K.right, K.right + 9);
  return (
    <>
      {/* Left zone */}
      <Window kind="terminal" rect={LT} z={10} squareTop opacity={phase === 2 ? 1 - x2 : 1} />
      {phase === 2 && <Window kind="pdf" rect={LT} z={11} squareTop opacity={clamp(x2 * 1.4)} />}
      {phase === 0 && <TabBar zone={L} tabs={["pdf", "terminal"]} selected={1} z={12} />}
      {phase === 1 && (
        <>
          <div style={{ opacity: 1 - x1 }}><TabBar zone={L} tabs={["pdf", "terminal"]} selected={1} z={12} /></div>
          <div style={{ opacity: x1 }}><TabBar zone={L} tabs={["pdf", "terminal", "browser"]} selected={2} z={13} /></div>
        </>
      )}
      {phase === 2 && (
        <>
          <div style={{ opacity: 1 - x2 }}><TabBar zone={L} tabs={["pdf", "terminal", "browser"]} selected={2} z={12} /></div>
          <div style={{ opacity: x2 }}><TabBar zone={L} tabs={["pdf", "terminal"]} selected={0} z={13} /></div>
        </>
      )}
      {/* Right zone */}
      {phase === 0 && <StackShown t={t} kinds={["browser", "notes"]} keys={rKeys} rect={RT} square z={20} />}
      {phase === 0 && (
        <TabBar zone={R} tabs={["browser", "notes"]} selected={sprTo(t, rKeys, S.ui)} z={30} picker={pickerOn ? { index: filter ? 0 : 1, filter } : null} />
      )}
      {phase > 0 && <Window kind="notes" rect={notesRect} z={20} squareTop={phase === 2 ? mb > 0.3 : mv < 0.3} focused={phase === 1} />}
      {phase > 0 && <Window kind="browser" rect={browserRect} z={40} squareTop focused={phase === 2} />}
      {phase === 1 && <div style={{ opacity: 1 - x1 }}><TabBar zone={R} tabs={["browser", "notes"]} selected={0} z={30} /></div>}
      {phase === 2 && <div style={{ opacity: x2 }}><TabBar zone={R} tabs={["notes", "browser"]} selected={1} z={30} /></div>}
    </>
  );
};

// ---------------------------------------------------------------- the section

const CAPTIONS = [
  { at: P.layouts + 4, out: P.snap - 12, parts: [{ text: "12 built-in layouts." }, { text: "Or draw your own.", accent: true }] },
  { at: P.snap + 2, out: P.stacks - 10, parts: [{ text: "Hold Shift." }, { text: "Drop it in a zone.", accent: true }] },
  { at: P.stacks + 2, out: P.iso - 10, parts: [{ text: "Stack windows from any app." }, { text: "Switch in place.", accent: true }] },
  { at: P.iso + 2, out: P.drag - 10, parts: [{ text: "Pill or tab bar." }, { text: "Your call.", accent: true }] },
  { at: P.drag + 2, out: bar(23) - 10, parts: [{ text: "Drag a tab" }, { text: "to another zone.", accent: true }] },
  { at: bar(23), out: P.keys - 10, parts: [{ text: "Changed your mind?" }, { text: "Bring it back.", accent: true }] },
  { at: P.keys + 2, out: bar(27) - 10, parts: [{ text: "Pick a window" }, { text: "by typing its title.", accent: true }] },
  { at: bar(27), out: P.end - 4, parts: [{ text: "Or move it" }, { text: "with ⌃⌥ and an arrow.", accent: true }] },
];

const COMBOS = [
  { at: GRAB.pdf + 4, keys: ["⇧"], label: "Shift", hold: GRAB.pdfDrop - GRAB.pdf - 4 },
  { at: GRAB.br + 4, keys: ["⇧"], label: "Shift", hold: GRAB.brDrop - GRAB.br - 4 },
  { at: GRAB.notes + 4, keys: ["⇧"], label: "Shift", hold: GRAB.notesDrop - GRAB.notes - 4 },
  { at: GRAB.term + 4, keys: ["⇧"], label: "Shift", hold: GRAB.termDrop - GRAB.term - 4 },
  { at: GRAB.e1, keys: ["⌃", "⌥", "E"], hold: 10 },
  { at: GRAB.e2, keys: ["⌃", "⌥", "E"], hold: 14 },
  { at: K.picker, keys: ["⌃", "⌥", "W"], hold: 8 },
  { at: K.typing[0], keys: ["D", "O", "C"], hold: 14 },
  { at: K.close, keys: ["↩"], label: "Return", hold: 12 },
  { at: K.left, keys: ["⌃", "⌥", "←"], hold: 18 },
  { at: K.right, keys: ["⌃", "⌥", "→"], hold: 18 },
];

export const Product: React.FC = () => {
  const t = useT();
  if (t < P.start || t > P.end + 40) return null;
  if (t >= P.end) return <Captions t={t} items={CAPTIONS} />;
  const enter = spr(t, P.enter, S.glide);
  const rect = mixRect(FULL, DEVICE, enter);
  const settle = 1 - clamp(enter * 1.2);
  const app = t < GRAB.pdf ? "Browser" : t < GRAB.br ? "Viewer" : t < P.stacks ? "Browser" : t < P.iso ? APPS[STACK[sel(t, STACK_KEYS)]].app : "Notes";
  const inIso = t >= P.iso && t < P.drag;
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {!inIso && (
        <Device rect={rect} app={app} cam={camAt(t)} blur={settle * 10} radius={18}>
          {t < P.stacks ? <SnapDesk t={t} /> : t < P.iso ? <StacksDesk t={t} /> : t < P.keys ? <DragDesk t={t} /> : <KeysDesk t={t} />}
        </Device>
      )}
      {inIso && <Isolation t={t} />}
      {t >= P.layouts + 6 && t < P.snap + 4 && (
        <div style={{ position: "absolute", left: 0, right: 0, top: DEVICE.y + DEVICE.h - 92, display: "flex", justifyContent: "center", opacity: envelope(t, P.layouts + 6, P.snap - 8, 10, 10), zIndex: 60 }}>
          <RollLabel t={t} at={P.layouts} every={15} labels={LAYOUT_UNITS.map((l) => l.name)} />
        </div>
      )}
      <Captions t={t} items={CAPTIONS} />
      <KeyCombo t={t} combos={COMBOS} />
    </AbsoluteFill>
  );
};
