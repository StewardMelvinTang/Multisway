import React from "react";
import { clamp, lerp, type Rect } from "../lib/motion";
import type { WinProps } from "../stage/Window";
import { RealLook, useLook } from "../explore/real/look";
import { BAR_CORNER, NoToolbar, PlacedAt, SidebarGround, Toolbar, TOOLBAR, TrafficLights, usePal, WINDOW_CORNER } from "../explore/real/mac";
import { CHANNELS_W, chatBar, ChannelList } from "../explore/real/apps/chat";
import { APP_VIEWS } from "../explore/real/apps";
import { WindowEdge, windowShadow, type AppProps } from "../explore/real/RealWindow";
import { useT } from "../lib/time";
import { DESK_H, DESK_W } from "./desk";
import { FolderInside } from "./folder";
import { FRAME } from "./time";

// Version 5's window: the studio cut's `Win` (src/studio/kit.tsx), which that cut keeps
// using, without its cap on the chat window's line length. The studio cut capped the chat's lines at the
// measure they have at 480 pt because its layouts resized the chat; v5's chat is only ever 576 pt
// wide in the left zone, and the Switch chapter draws it with the plain Window, so the cap would
// re-wrap its messages at the cut between the chapters. Everything else is the studio cut's (see there):
// laid out at a whole-point size, placed by a transform, the top corners eased between a free window's and those under a tab bar, the
// content laid out once at `layout` while the frame moves.

export type WinOpts = WinProps & {
  /**
   * 0..1: how far the window is under a tab bar: there its top corners have the radius for which the app fills the gaps
   * beside them (BAR_CORNER), a free window has its own (WINDOW_CORNER). Eased by the scene,
   * so a window that changes between the tab-bar frame and the zone frame rounds its corners as it
   * resizes instead of switching them in one sample. Default: `squareTop`.
   */
  square?: number;
  /**
   * The edge that stays put while the window resizes. The window is laid out at a whole-point size
   * and placed from this edge (see `Win`). "bottom" for a window that grows up into a tab bar's
   * strip (the pill / tab bar change), "top" otherwise.
   */
  anchor?: "top" | "bottom";
  /** 0..1: the shadow's strength (a window tucking in under another lets its shadow go). */
  shadow?: number;
  /**
   * Draw the content under a rotation too small to see (GLIDE), so Skia positions its glyphs at
   * sub-pixel precision in y instead of snapping them to whole device pixels. For a still window
   * whose text a moving neighbour's shadow passes over: there the snapped glyphs ("$" in the sheet,
   * 40.47 s) changed in single motion-blur samples while the shadow's edge crossed them. Measured on
   * a full-resolution slice: the pops go (2 to 0) and the text is as sharp (gradient energy 22.42 /
   * 22.44); promoting a layer instead also removed them but softened the text by 16 %.
   * Default: on for the spreadsheet (its dense columns of figures), off for the others, so no
   * window ever switches between the two ways of drawing text.
   */
  glide?: boolean;
  /**
   * Lay the content out once at this size instead of the frame's (motion table: arrive, and
   * `layoutFor`), so it does not re-wrap while the frame moves. The frame crops it (from the top, or
   * from the bottom with `anchor` "bottom"), or with `fit` "scale" draws it scaled by the frame's width.
   */
  layout?: { w: number; h: number };
  fit?: "crop" | "scale";
  /** A CSS mask over the whole window and its shadow (the tab switch's reveal, `iris`). */
  mask?: string;
  /** The window's shadow as a CSS box-shadow, instead of macOS's own (BrowserWin draws it itself). */
  cast?: string;
  /** Draws the window's inside, instead of the app's own view (the windows below that keep one layout at every width). */
  content?: React.FC<AppProps>;
};

/** The smallest turn Skia does not treat as axis-aligned (sin > 1/4096): 0.2 pt across a window. */
const GLIDE = "0.015deg";

/**
 * A window placed by a transform instead of left/top, laid out at a whole-point size.
 *
 * - Chrome snaps a box's left/top (its border, background and shadow) to whole layout pixels, so a
 *   window gliding slowly stepped a whole point at a time while its text moved by fractions; a
 *   translate is drawn at the fractional position.
 * - Content anchored to the far edge (a chat's messages sit on the window's bottom) is placed at
 *   translate + a layout offset that Chrome snaps to whole points on its own. With a fractional
 *   height the two roundings disagree as the height sweeps: the content crept by a fraction of a
 *   point and jumped back a whole one, in single motion-blur samples (the one-frame pops in the pill
 *   to tab bar change, 14.6 s and 16.6 s). So the layout size is a whole number of points and the
 *   window is placed from its `anchor` edge: that edge, and everything hung on it, sits exactly where
 *   the rect says in every sample; the other edge moves in whole-point steps in one direction only.
 * - The shadow and the rounded clip are drawn here, by one box whose top radius follows `square`
 *   continuously; stage/Window (shared with the frozen cuts) only knows square or round.
 */
export const Win: React.FC<WinOpts> = ({ square, anchor = "top", shadow: shadowK = 1, glide, layout, fit = "crop", mask, cast, content: Content, ...props }) => {
  const pal = usePal();
  const look = useLook();
  const now = useT();
  const { rect, focused = false, opacity = 1, scale = 1, lift = 0, squareTop = false } = props;
  const w = Math.max(1, Math.round(rect.w));
  const h = Math.max(1, Math.round(rect.h));
  // The content's own layout size: the frame's size unless the scene fixes it while the
  // frame moves. Cropped by the frame, or scaled with it as a whole ("scale": by the frame's width,
  // cropped at the far edge).
  const lw = layout ? Math.max(1, layout.w) : w;
  // h 0: the frame's own height (layoutFor holds only the width).
  const lh = layout ? (layout.h > 0 ? Math.max(1, layout.h) : h) : h;
  const k0 = layout && fit === "scale" ? w / lw : 1;
  const fitted = Math.abs(k0 - 1) < 1e-6 ? 1 : k0;
  const contentTop = anchor === "bottom" && layout ? h - lh * fitted : 0;
  const y = anchor === "bottom" ? rect.y + rect.h - h : rect.y;
  const sq = clamp(square ?? (squareTop ? 1 : 0));
  const r = WINDOW_CORNER;
  const top = lerp(r, BAR_CORNER, sq);
  const radius = `${top}px ${top}px ${r}px ${r}px`;
  const shadow = cast ?? windowShadow(pal, focused, lift, (look?.shadow ?? 1) * shadowK);
  const View = Content ?? APP_VIEWS[props.kind];
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, zIndex: props.z, transform: `translate(${rect.x}px, ${y}px)` }}>
      <div style={{ position: "absolute", left: 0, top: 0, width: w, height: h, opacity, scale: String(scale * (1 + 0.012 * lift)), borderRadius: radius, boxShadow: shadow, maskImage: mask, WebkitMaskImage: mask }}>
        <div style={{ position: "absolute", inset: 0, borderRadius: "inherit", overflow: "hidden", rotate: glide ?? props.kind === "sheet" ? GLIDE : undefined, background: layout ? pal.bg : undefined }}>
          {/* One wrapper whether or not the content has its own layout size, so the element tree
              is the same before, during and after a move. */}
          <div style={{ position: "absolute", left: 0, top: contentTop, width: lw, height: lh, transformOrigin: "0 0", scale: fitted === 1 ? undefined : String(fitted) }}>
            <PlacedAt x={rect.x} y={y + contentTop}>
              <Inside view={View} kind={props.kind} w={lw} h={lh} focused={focused} t={now} />
            </PlacedAt>
          </div>
        </div>
        <WindowEdge radius={radius} />
      </div>
    </div>
  );
};

/**
 * A step that shows from the first output frame at or after `at`: on the boundary before that frame, so
 * no motion-blur sample of any frame blends the picture before it with the one after (a tab switch).
 */
export const onFrame = (at: number) => (Math.ceil(at / FRAME - 0.01) - 0.5) * FRAME;

/** A window's inside drawn by `view` (RealWindow's box, without its shadow, edge and corners). */
const Inside: React.FC<AppProps & { view: React.FC<AppProps> }> = ({ view: View, ...app }) => {
  const pal = usePal();
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: app.w, height: app.h, background: pal.bg, color: pal.text, overflow: "hidden" }}>
      <View {...app} />
    </div>
  );
};

// ---------------------------------------------------------------- windows that keep one layout
//
// The app views (explore/real/apps, shared with the frozen cuts) change their layout in one step at
// certain widths: the chat shows its channel list from 600 pt, the browser another toolbar and header
// from 560 pt, the sheet a third group of buttons from 620 pt and lower rows under 560 pt of height, the
// notes a wider list from 560 pt. While a window is resized on screen that step reads as a jump.
// The windows below keep one layout at every size; what has to appear is uncovered.

/**
 * The chat's longest line of text: the room it has at its narrowest with the channel list shown (610
 * wide in the divider's swings), so its messages never re-wrap from the first layout change on.
 */
export const CHAT_LINES = 312;

/** How far the channel list is in the window (0..1), for ChatInside. */
const ListShown = React.createContext(0);
/** 0..1: the channel's name in the toolbar. With the list in and a pill in the middle of the zone it would stand half under the pill. */
const NameShown = React.createContext(1);

/**
 * The chat with one layout at every width: the messages make room as the channel
 * list glides in from the left (as the folder's sidebar does in Move).
 */
const ChatInside: React.FC<AppProps> = ({ w, h, focused, ...app }) => {
  const list = clamp(React.useContext(ListShown));
  const name = clamp(React.useContext(NameShown));
  const pal = usePal();
  const s = CHANNELS_W * list;
  const Chat = APP_VIEWS.chat;
  return (
    <>
      {/* The messages, in the layout without the list, in the room beside it. */}
      <div style={{ position: "absolute", left: s, top: 0, width: w - s, height: h, overflow: "hidden", background: pal.bg }}>
        <NoToolbar.Provider value>
          <Chat {...app} w={599} h={h} focused={focused} />
        </NoToolbar.Provider>
      </div>
      {/* One toolbar over them: its title keeps clear of the window's controls and of the list. */}
      <div style={{ position: "absolute", left: s, top: 0, width: w - s, height: TOOLBAR + 16, overflow: "hidden", zIndex: 5 }}>
        <Toolbar focused={focused} solid controls={false} from={92 + (CHANNELS_W + 12 - 92) * list - s} {...chatBar(599, pal.text2, pal.text, name)} />
      </div>
      {/* (Drawn here and not by `Sidebar`, which brings the window's controls along: they stay where they are. So do its words: the
          sheet uncovers them.) */}
      {list > 0.001 && (
        <div style={{ position: "absolute", left: 0, top: 0, bottom: 0, width: CHANNELS_W, transform: `translateX(${s - CHANNELS_W}px)`, zIndex: 6, overflow: "hidden" }}>
          <SidebarGround x={s - CHANNELS_W} />
          <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR, transform: `translateX(${CHANNELS_W - s}px)` }}>
            <ChannelList />
          </div>
        </div>
      )}
      <div style={{ position: "absolute", left: 0, top: 0, zIndex: 7 }}>
        <TrafficLights focused={focused} cy={TOOLBAR / 2} />
      </div>
    </>
  );
};

/**
 * The chat window. `list` 0..1: how far its channel list is in. `lines`: the cap on its lines (none: as wide as there is room).
 * `name` 0..1: the channel's name in its toolbar.
 */
export const ChatWin: React.FC<Omit<WinOpts, "kind" | "content"> & { list: number; lines?: number; name?: number }> = ({ list, lines, name = 1, ...win }) => {
  const look = useLook();
  return (
    <RealLook.Provider value={look && lines ? { ...look, chatMeasure: lines } : look}>
      <ListShown.Provider value={list}>
        <NameShown.Provider value={name}>
          <Win {...win} kind="chat" content={ChatInside} />
        </NameShown.Provider>
      </ListShown.Provider>
    </RealLook.Provider>
  );
};

const SheetInside: React.FC<AppProps> = ({ w, h, ...app }) => <APP_VIEWS.sheet {...app} w={Math.max(w, 620)} h={Math.max(h, 560)} />;
const NotesInside: React.FC<AppProps> = ({ w, ...app }) => <APP_VIEWS.notes {...app} w={Math.min(w, 559)} />;
/** The sheet and the notes in the zones of Shape and after, one layout at every size. */
export const STEADY: Partial<Record<AppProps["kind"], React.FC<AppProps>>> = { sheet: SheetInside, notes: NotesInside };

/** How far past the desktop's edges a shadow is still drawn (desk points). */
const REACH = 320;
/**
 * Its children, everywhere but over `hole`: drawn in four boxes round it. (One `clip-path` with a hole in it does the same in one element,
 * and made the browser leave whole windows out of single frames.)
 */
export const Around: React.FC<{ hole: Rect; opacity?: number; children: React.ReactNode }> = ({ hole, opacity, children }) => {
  const right = hole.x + hole.w, bottom = hole.y + hole.h, end = { x: DESK_W + REACH, y: DESK_H + REACH };
  const boxes = [[-REACH, -REACH, end.x, hole.y], [-REACH, bottom, end.x, end.y], [-REACH, hole.y, hole.x, bottom], [right, hole.y, end.x, bottom]];
  return (
    <>
      {boxes.map(([l, t, r, b], i) => (
        <div key={i} style={{ position: "absolute", left: l, top: t, width: Math.max(0, r - l), height: Math.max(0, b - t), overflow: "hidden", opacity }}>
          <div style={{ position: "absolute", left: -l, top: -t }}>{children}</div>
        </div>
      ))}
    </>
  );
};

/**
 * The free browser window of Move, Touch and Displays, with a shadow of its own, deeper than macOS's, so that
 * it does not melt into what lies behind it. `carry` 0..1: resting to held. At
 * rest it has a hairline and a shadow that separate white from the white chat behind it; held, the shadow
 * drops lower and spreads. `dark`: a dark window's body beside it, where the shadow is drawn at `k` of its
 * strength (over the terminal's dark grey it read as a black halo). `turn`: the lean, about a desk point.
 */
export const BrowserWin: React.FC<Omit<WinOpts, "kind" | "content" | "cast" | "lift"> & { carry?: number; dark?: { rect: Rect; k: number }; turn?: { x: number; y: number; deg: number }; /** 0..1: how much of its shadow there is (a window that closes). */ shade?: number }> = ({ carry = 0, dark, turn, shade = 1, ...win }) => {
  const c = clamp(carry, 0, 1.1);
  const { rect, opacity = 1, scale = 1 } = win;
  const w = Math.max(1, Math.round(rect.w));
  const h = Math.max(1, Math.round(rect.h));
  const grown = scale * (1 + 0.008 * c);
  const shadow = [
    `0 ${lerp(2, 5, c)}px ${lerp(7, 14, c)}px rgba(0,0,0,${lerp(0.14, 0.12, c)})`,
    `0 ${lerp(10, 22, c)}px ${lerp(30, 48, c)}px rgba(0,0,0,${lerp(0.24, 0.22, c)})`,
    `0 ${lerp(20, 44, c)}px ${lerp(64, 110, c)}px rgba(0,0,0,${lerp(0.18, 0.34, c)})`,
  ].join(", ");
  const turned: React.CSSProperties = { position: "absolute", left: 0, top: 0, width: 0, height: 0, transformOrigin: turn ? `${turn.x}px ${turn.y}px` : undefined, rotate: turn && Math.abs(turn.deg) > 0.001 ? `${turn.deg}deg` : undefined };
  const cast = (
    <div style={turned}>
      <div style={{ position: "absolute", left: 0, top: 0, width: w, height: h, transform: `translate(${rect.x}px, ${rect.y}px) scale(${grown})`, borderRadius: WINDOW_CORNER, boxShadow: shadow, opacity: opacity * shade }} />
    </div>
  );
  const r = dark?.rect;
  return (
    <>
      {r ? (
        <>
          {/* Everywhere but over the dark body, then over it, fainter: the cut runs along that window's own edge. */}
          <Around hole={r}>{cast}</Around>
          <div style={{ position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, overflow: "hidden", opacity: dark.k }}>
            <div style={{ position: "absolute", left: -r.x, top: -r.y }}>{cast}</div>
          </div>
        </>
      ) : (
        cast
      )}
      <div style={turned}>
        <Win {...win} scale={grown} kind="browser" content={FolderInside} cast="0 0 0 0.75px rgba(0,0,0,0.20)" />
      </div>
    </>
  );
};
