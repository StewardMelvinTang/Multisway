import React from "react";
import { AbsoluteFill } from "remotion";
import { ACCENT, C, FONT, UI } from "../theme";
import { clamp, drift, ease, envelope, glide1, glide2, lerp, mixRect, press, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { bar, beat, useT } from "../lib/time";
import { stackFrame, zones } from "../lib/layout";
import { Window } from "../stage/Window";
import { TabBar, tabBarTabCenter } from "../stage/StackBars";
import { Divider, LayoutMenu, Pointer } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { Captions, Device, DESK, DEVICE, W, type Cam } from "./kit";
import { L, P, R } from "./product";

// 0:56–1:12 — "Also built in" (bars 29–34): the display steps aside for a feature list whose items
// light up while each plays (Studio 3.0), then two displays with their own layouts (bars 35–36).

export const F = {
  start: P.end,
  menu: P.end + 38,
  menuClose: P.end + 108,
  resize: bar(31),
  split: bar(33),
  splitClick: beat(130),
  back: bar(34),
  alone: bar(34) + 30,
  displays: bar(35),
  d2: bar(35) + 8,
  end: bar(37),
};

const FEAT: Rect = { x: W - 1060 - 90, y: 219, w: 1060, h: 662.5 };
export const D1: Rect = { x: 120, y: 318, w: 820, h: 512.5 };
export const D2: Rect = { x: 980, y: 318, w: 820, h: 512.5 };

const ITEMS = ["12 built-in layouts", "Resize neighbours together", "Split and combine zones", "Stacks that come back", "Leave apps alone"];
const ACTIVE: [number, number][] = [
  [F.start + 8, 0],
  [F.resize, 1],
  [F.split, 2],
  [F.back, 3],
  [F.alone, 4],
];

const GLYPH = { x: 1329, y: 12 };
const MENU_X = DESK.w - 270 - 8;
const ITEM_TOP = 26 + 5 + 23;
const nTab = tabBarTabCenter(R, 2, 0);

const PTR: K2[] = [
  [F.start, 1080, 560, true],
  [F.menu - 6, GLYPH.x - 2, GLYPH.y + 2, true],
  [F.menu + 6, GLYPH.x - 2, GLYPH.y + 2, true],
  [F.menu + 20, 1290, ITEM_TOP + 12],
  [F.menu + 56, 1290, ITEM_TOP + 25 * 11 + 10, true],
  [F.menuClose + 2, 1290, ITEM_TOP + 25 * 11 + 10, true],
  [F.resize - 2, 721, 480, true],
  [F.resize + 8, 721, 480, true],
  [F.resize + 42, 521, 480, true],
  [F.resize + 72, 521, 480, true],
  [F.resize + 106, 721, 480, true],
  [F.split - 2, 760, 500],
  [F.split + 8, nTab.x - 10, nTab.y + 3, true],
  [F.split + 14, nTab.x - 10, nTab.y + 3, true],
  [F.split + 24, nTab.x + 40, nTab.y + 50, true],
  [F.splitClick + 6, nTab.x + 40, nTab.y + 50, true],
  [F.back + 6, 1100, 640, true],
];

/** The split right zone: upper half keeps the browser, lower half takes the notes window. */
const RU: Rect = { x: R.x, y: R.y, w: R.w, h: R.h / 2 };
const RL: Rect = { x: R.x, y: R.y + R.h / 2, w: R.w, h: R.h / 2 };

/** The desk during the feature list (and on the first display afterwards). */
export const FeatureDesk: React.FC<{ t: number; pointer?: boolean; hideMorphing?: boolean }> = ({ t, pointer = true, hideMorphing = false }) => {
  const seam = glide1(t, [
    [F.resize + 8, 720],
    [F.resize + 42, 520, true],
    [F.resize + 72, 520, true],
    [F.resize + 106, 720],
  ]);
  const left: Rect = { x: 0, y: L.y, w: seam, h: L.h };
  const right: Rect = { x: seam, y: R.y, w: DESK.w - seam, h: R.h };
  const split = t >= F.splitClick ? spr(t, F.splitClick, S.soft) : 0;
  const menu = t < F.menu ? 0 : t < F.menuClose ? spr(t, F.menu, S.ui) : 1 - spr(t, F.menuClose, S.snap);
  const p = glide2(t, PTR);
  const hover = t >= F.menu + 16 && t < F.menuClose ? Math.max(0, Math.min(11, Math.floor((p.y - ITEM_TOP) / 25))) : null;
  const line = envelope(t, F.resize - 6, F.resize + 112, 6, 8);
  const grip = envelope(t, F.resize + 8, F.resize + 106, 6, 6);
  const ctx = t < F.split + 14 ? 0 : t < F.splitClick ? spr(t, F.split + 14, S.pop) : 1 - tween(t, F.splitClick, F.splitClick + 6);
  const rTabs = 1 - tween(t, F.splitClick, F.splitClick + 8);
  const seamSplit = envelope(t, F.splitClick + 2, F.splitClick + 40, 8, 14);
  return (
    <>
      {!hideMorphing && <Window kind="pdf" rect={stackFrame(left, true)} z={11} squareTop />}
      <TabBar zone={left} tabs={["pdf", "terminal"]} selected={0} z={12} />
      {split > 0 && !hideMorphing && <Window kind="notes" rect={mixRect(stackFrame(right, true), RL, split)} z={19} opacity={clamp(split * 1.5)} squareTop={split < 0.5} focused={split >= 0.5} />}
      {!hideMorphing && <Window kind="browser" rect={split > 0 ? mixRect(stackFrame(right, true), RU, split) : stackFrame(right, true)} z={20} focused={split < 0.5} squareTop={split < 0.5} />}
      {rTabs > 0 && (
        <div style={{ opacity: rTabs }}>
          <TabBar zone={right} tabs={["notes", "browser"]} selected={1} z={21} hover={t >= F.split + 4 && t < F.splitClick ? 0 : null} />
        </div>
      )}
      {seamSplit > 0 && <div style={{ position: "absolute", left: R.x + 40, top: R.y + R.h / 2 - 1, width: R.w - 80, height: 2, borderRadius: 1, zIndex: 2401, background: "rgba(106,155,242,0.8)", opacity: seamSplit }} />}
      <Divider x={seam} top={L.y} bottom={DESK.h} opacity={line} grip={grip} />
      <LayoutMenu x={MENU_X} y={26} reveal={menu} hover={hover} checked={0} />
      {ctx > 0 && <ContextMenu x={nTab.x - 4} y={nTab.y + 16} reveal={ctx} hover={t >= F.split + 24 ? 1 : null} />}
      {pointer && t < F.back + 30 && (
        <Pointer
          x={p.x}
          y={p.y}
          clicks={[F.menu, F.split + 14, F.splitClick]}
          opacity={1 - tween(t, F.back + 6, F.back + 20)}
          pressed={Math.max(press(t, F.menu, F.menu + 4), press(t, F.resize + 8, F.resize + 106), press(t, F.splitClick, F.splitClick + 4))}
        />
      )}
    </>
  );
};

/** A tab's right-click menu (README "Drag to snap and pick a window"). */
const ContextMenu: React.FC<{ x: number; y: number; reveal: number; hover: number | null }> = ({ x, y, reveal, hover }) => (
  <div
    style={{
      position: "absolute",
      left: x,
      top: y,
      width: 210,
      zIndex: 2800,
      padding: 5,
      borderRadius: 10,
      transformOrigin: "0 0",
      scale: String(0.9 + 0.1 * clamp(reveal, 0, 1.05)),
      opacity: clamp(reveal * 2),
      background: "rgba(30,37,51,0.9)",
      backdropFilter: "blur(28px) saturate(1.6)",
      boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.5)`,
      fontFamily: FONT,
      fontSize: 13,
      color: UI.primary(0.9),
    }}
  >
    {["Split Right", "Split Below", "Close Window", "Edit Zones…"].map((label, i) => (
      <React.Fragment key={label}>
        {i === 2 && <div style={{ height: 1, margin: "4px 8px", background: UI.separator }} />}
        <div style={{ height: 24, padding: "0 10px", display: "flex", alignItems: "center", borderRadius: 6, background: hover === i ? C.blue600 : "transparent", color: hover === i ? "#fff" : undefined }}>{label}</div>
      </React.Fragment>
    ))}
  </div>
);

/** Three windows snapping into Three Columns on the second display, one per beat. */
const SecondDesk: React.FC<{ t: number }> = ({ t }) => {
  const cols = zones("threeColumns", DESK.w, DESK.h);
  const kinds: Kind[] = ["terminal", "browser", "notes"];
  return (
    <>
      {kinds.map((k, i) => {
        const at = beat(138 + i);
        const p = spr(t, at - 4, S.soft);
        const r = cols[i];
        return <Window key={k} kind={k} rect={{ ...r, y: r.y + (1 - p) * 40 }} z={10 + i} opacity={clamp(p * 1.8)} scale={0.95 + 0.05 * p} focused={i === 2} />;
      })}
    </>
  );
};

const camAt = (t: number, zoom: number, x: number, y: number): Cam => ({ zoom: zoom + 0.016, x: x + drift(t, 1) * 9, y: y + drift(t, 4) * 5 });

export const DisplaysView: React.FC<{ t: number; opacity?: number; spread?: number; hideMorphing?: boolean }> = ({ t, opacity = 1, spread = 1, hideMorphing = false }) => {
  const d2 = spr(t, F.d2, S.glide);
  return (
    <AbsoluteFill style={{ opacity }}>
      <Device rect={D1} app="Viewer" cam={camAt(t, 1, 720, 450)} rotY={6 * spread}>
        <FeatureDesk t={t} pointer={false} hideMorphing={hideMorphing} />
      </Device>
      <Device rect={{ ...D2, x: lerp(W + 40, D2.x, d2) }} app="Terminal" cam={camAt(t, 1, 720, 450)} rotY={-6 * spread} opacity={clamp(d2 * 2)}>
        <SecondDesk t={t} />
      </Device>
    </AbsoluteFill>
  );
};

export const Features: React.FC = () => {
  const t = useT();
  if (t < F.start || t > F.end + 30) return null;
  if (t >= F.end) return <Captions t={t} items={CAPTIONS} />;
  const aside = spr(t, F.start, { w: 11, z: 0.86 });
  const toDisplays = spr(t, F.displays, S.glide);
  const rect = t < F.displays ? mixRect(DEVICE, FEAT, aside) : mixRect(FEAT, D1, toDisplays);
  // The displays face each other, then flatten before the end card lifts their windows off.
  const flat = 1 - tween(t, F.end - 26, F.end - 2, ease.inOutCubic);
  const rotY = t < F.displays ? -7 * aside : lerp(-7, 6, toDisplays) * flat;
  const zoom = glide1(t, [
    [F.menu - 18, 1],
    [F.menu + 2, 1.7],
    [F.menuClose - 4, 1.7],
    [F.menuClose + 18, 1],
  ]);
  const camX = glide1(t, [
    [F.menu - 18, 720],
    [F.menu + 2, 1012],
    [F.menuClose - 4, 1012],
    [F.menuClose + 18, 720],
  ]);
  const camY = glide1(t, [
    [F.menu - 18, 450],
    [F.menu + 2, 268],
    [F.menuClose - 4, 268],
    [F.menuClose + 18, 450],
  ]);
  const active = ACTIVE.filter((a) => t >= a[0]).pop()?.[1] ?? -1;
  const listOut = tween(t, F.displays - 10, F.displays + 8, ease.inOutCubic);
  return (
    <AbsoluteFill style={{ fontFamily: FONT }}>
      {t < F.displays ? (
        <Device rect={rect} app={t < F.menuClose ? "Viewer" : "Browser"} cam={camAt(t, zoom, camX, camY)} rotY={rotY}>
          <FeatureDesk t={t} />
        </Device>
      ) : (
        <>
          <Device rect={rect} app="Viewer" cam={camAt(t, 1, 720, 450)} rotY={rotY}>
            <FeatureDesk t={t} pointer={false} />
          </Device>
          <Device rect={{ ...D2, x: lerp(W + 40, D2.x, spr(t, F.d2, S.glide)) }} app="Terminal" cam={camAt(t, 1, 720, 450)} rotY={-6 * flat} opacity={clamp(spr(t, F.d2, S.glide) * 2)}>
            <SecondDesk t={t} />
          </Device>
        </>
      )}
      {listOut < 1 && (
        <div style={{ position: "absolute", left: 110, top: 0, bottom: 0, width: 600, display: "flex", flexDirection: "column", justifyContent: "center", gap: 24 }}>
          <div style={{ fontSize: 22, fontWeight: 650, letterSpacing: "0.14em", color: C.blue300, opacity: clamp(spr(t, F.start + 6, S.ui) * 2) * (1 - listOut), marginBottom: 8 }}>ALSO BUILT IN</div>
          {ITEMS.map((label, i) => {
            const p = spr(t, F.start + 10 + i * 3, S.pop);
            const on = i === active;
            const onP = on ? spr(t, ACTIVE[i][0], S.ui) : 0;
            const offP = i < active && ACTIVE[i + 1] ? spr(t, ACTIVE[i + 1][0], S.ui) : 0;
            const level = on ? lerp(0.42, 1, onP) : i < active ? lerp(1, 0.6, offP) : 0.42;
            const weight = on ? lerp(520, 650, onP) : i < active ? lerp(650, 520, offP) : 520;
            const bar = on ? onP : i < active ? 1 - offP : 0;
            const q = tween(t, F.displays - 10 + (ITEMS.length - 1 - i) * 1.5, F.displays + (ITEMS.length - 1 - i) * 1.5, ease.inOutCubic);
            return (
              <div
                key={label}
                style={{
                  display: "flex",
                  alignItems: "center",
                  gap: 18,
                  opacity: clamp(p * 1.6) * level * (1 - q),
                  translate: `${(1 - clamp(p)) * -30 + 10 * onP}px ${q * -16}px`,
                  filter: `blur(${(1 - clamp(p)) * 8 + q * 6}px)`,
                }}
              >
                <div style={{ width: 5, height: 44, borderRadius: 3, background: ACCENT, scale: `1 ${bar}`, opacity: bar > 0.001 ? 1 : 0, boxShadow: `0 0 18px rgba(106,155,242,${0.6 * bar})` }} />
                <div style={{ fontSize: 48, fontWeight: weight, letterSpacing: "-0.02em", color: C.mist50, whiteSpace: "nowrap" }}>{label}</div>
              </div>
            );
          })}
        </div>
      )}
      <Captions t={t} items={CAPTIONS} />
    </AbsoluteFill>
  );
};

const CAPTIONS = [{ at: F.displays + 4, out: F.end - 6, parts: [{ text: "Each display keeps" }, { text: "its own layout.", accent: true }] }];

