import React from "react";
import { useT } from "../../lib/time";
import type { WinProps } from "../../stage/Window";
import type { Kind } from "../../stage/apps";
import { useLook } from "./look";
import { BAR_CORNER, PlacedAt, usePal, WINDOW_CORNER, type Pal } from "./mac";
import { APP_VIEWS } from "./apps";

// A window of the current macOS for the realistic desktop: the same props as stage/Window, so every scene of the
// launch cut draws it unchanged. The shell (corners, shadow, edge, lift, tilt, depth of field) is
// here; each app draws its own toolbar and content (./apps).

export type AppProps = {
  w: number;
  h: number;
  focused: boolean;
  /** Film time in T (30 fps units), for small live details such as a caret. */
  t: number;
  kind: Kind;
};

/**
 * The shadow under a window: a hairline round it, a close one and a wide one. The front window's is deeper and falls lower,
 * so one sees at once which it is; a window being carried goes a little higher still. `strength` 0..1: how much of it.
 */
export function windowShadow(pal: Pal, focused: boolean, lift = 0, strength = 1): string {
  const a = pal.dark ? 1.5 : 1;
  const k = a * strength;
  const c = (alpha: number) => `rgba(8,14,32,${(alpha * k).toFixed(4)})`;
  if (lift > 0) return `0 0 0 0.75px ${c(0.2)}, 0 4px 12px ${c(0.12)}, 0 ${20 + 14 * lift}px ${54 + 28 * lift}px ${c(0.25 + 0.05 * lift)}`;
  return focused ? `0 0 0 0.75px ${c(0.2)}, 0 4px 12px ${c(0.12)}, 0 20px 54px ${c(0.25)}` : `0 0 0 0.75px ${c(0.17)}, 0 2px 7px ${c(0.07)}, 0 9px 26px ${c(0.13)}`;
}

/** The light on a window's edge: brightest along the top, over the content, so dark windows show it most. */
export const WindowEdge: React.FC<{ radius: string }> = ({ radius }) => {
  const pal = usePal();
  const k = pal.dark ? 0.5 : 1;
  return <div style={{ position: "absolute", inset: 0, borderRadius: radius, boxShadow: `inset 0 1px 0.5px rgba(255,255,255,${0.46 * k}), inset 0 0 0 0.75px rgba(255,255,255,${0.2 * k})`, pointerEvents: "none", zIndex: 51 }} />;
};

export const RealWindow: React.FC<WinProps> = ({ kind, rect, z, focused = false, opacity = 1, squareTop = false, scale = 1, lift = 0, tilt = 0, blur = 0, shade = 0 }) => {
  const pal = usePal();
  const look = useLook();
  const t = useT();
  const r = WINDOW_CORNER;
  const top = squareTop ? BAR_CORNER : r;
  const radius = `${top}px ${top}px ${r}px ${r}px`;
  const View = APP_VIEWS[kind];
  return (
    <div
      style={{
        position: "absolute",
        left: rect.x,
        top: rect.y,
        width: rect.w,
        height: rect.h,
        zIndex: z,
        opacity,
        scale: String(scale * (1 + 0.012 * lift)),
        rotate: tilt ? `${tilt}deg` : undefined,
        borderRadius: radius,
        background: pal.bg,
        boxShadow: windowShadow(pal, focused, lift, look?.shadow ?? 1),
        overflow: "hidden",
        filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
        color: pal.text,
      }}
    >
      <PlacedAt x={rect.x} y={rect.y}>
        <View w={rect.w} h={rect.h} focused={focused} t={t} kind={kind} />
      </PlacedAt>
      {shade > 0 && <div style={{ position: "absolute", inset: 0, background: `rgba(0,0,0,${shade})`, zIndex: 50 }} />}
      <WindowEdge radius={radius} />
    </div>
  );
};
