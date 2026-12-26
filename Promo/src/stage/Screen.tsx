import React from "react";
import { C, FONT } from "../theme";
import { MENU_BAR } from "../lib/layout";
import { useLook } from "../explore/real/look";
import { RealMenuBar } from "../explore/real/menubar";

/**
 * A logical desktop of `w` × `h` points, scaled to the composition. Everything inside uses points,
 * so the same scene renders at any size.
 */
export const Screen: React.FC<{
  w: number;
  h: number;
  scale: number;
  app?: string;
  children: React.ReactNode;
  overlay?: React.ReactNode;
  camera?: { zoom: number; x: number; y: number };
}> = ({ w, h, scale, app = "Notes", children, overlay, camera }) => {
  const zoom = camera?.zoom ?? 1;
  // Keep the focus point centred, but never show past the desktop's edges.
  const fx = camera?.x ?? w / 2;
  const fy = camera?.y ?? h / 2;
  const tx = Math.min(0, Math.max(w - w * zoom, w / 2 - fx * zoom));
  const ty = Math.min(0, Math.max(h - h * zoom, h / 2 - fy * zoom));
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        width: w,
        height: h,
        scale: String(scale),
        transformOrigin: "0 0",
        overflow: "hidden",
        fontFamily: FONT,
        background: C.ink950,
      }}
    >
      <div style={{ position: "absolute", inset: 0, translate: `${tx}px ${ty}px`, scale: String(zoom), transformOrigin: "0 0" }}>
        <Wallpaper />
        {children}
        <MenuBar app={app} />
      </div>
      {overlay}
    </div>
  );
};

/** An original ink-blue wallpaper, made from the brand palette. */
export const Wallpaper: React.FC = () => (
  <div
    style={{
      position: "absolute",
      inset: 0,
      background: [
        "radial-gradient(ellipse 70% 60% at 18% 12%, rgba(74,125,224,0.42), transparent 70%)",
        "radial-gradient(ellipse 60% 70% at 88% 92%, rgba(61,112,214,0.30), transparent 70%)",
        "radial-gradient(ellipse 50% 40% at 70% 30%, rgba(108,130,168,0.18), transparent 70%)",
        `linear-gradient(160deg, ${C.ink800} 0%, ${C.ink900} 45%, ${C.ink950} 100%)`,
      ].join(","),
    }}
  />
);

/**
 * The menu bar. `clear` leaves out its tinted, blurred strip, so the wallpaper runs to the top of
 * the screen and only the text is drawn (with a soft shadow to keep it readable).
 */
export const MenuBar: React.FC<{ app: string; height?: number; clear?: boolean }> = (props) => {
  const look = useLook();
  return look ? <RealMenuBar look={look} app={props.app} height={props.height ?? MENU_BAR} /> : <StandInMenuBar {...props} />;
};

const StandInMenuBar: React.FC<{ app: string; height?: number; clear?: boolean }> = ({ app, height = MENU_BAR, clear = false }) => (
  <div
    style={{
      position: "absolute",
      left: 0,
      right: 0,
      top: 0,
      height,
      zIndex: 1000,
      display: "flex",
      alignItems: "center",
      padding: "0 14px",
      gap: 18,
      fontSize: 12.5,
      color: "rgba(244,247,251,0.9)",
      ...(clear
        ? { textShadow: "0 1px 3px rgba(6,10,30,0.45)" }
        : { background: "rgba(10,17,30,0.42)", backdropFilter: "blur(24px) saturate(1.5)", WebkitBackdropFilter: "blur(24px) saturate(1.5)" }),
    }}
  >
    <span style={{ fontWeight: 700 }}>{app}</span>
    {["File", "Edit", "View", "Window"].map((m) => (
      <span key={m} style={{ fontWeight: 450, opacity: 0.85 }}>
        {m}
      </span>
    ))}
    <span style={{ flex: 1 }} />
    <MenuBarGlyph />
    <span style={{ fontWeight: 500, opacity: 0.9 }}>Tue 10:24</span>
  </div>
);

/** Multisway's menu bar glyph (Multisway-MenuBarIcon.svg geometry), drawn white as macOS shows it. */
export const MenuBarGlyph: React.FC<{ size?: number; color?: string }> = ({ size = 16, color = "rgba(244,247,251,0.92)" }) => (
  <svg width={size * 1.125} height={size} viewBox="0 0 18 16" style={{ display: "block" }}>
    <path
      fill={color}
      d="M3.1 2H4.9C5.784 2 6.5 2.716 6.5 3.6V12.4C6.5 13.284 5.784 14 4.9 14H3.1C2.216 14 1.5 13.284 1.5 12.4V3.6C1.5 2.716 2.216 2 3.1 2ZM9.6 4.5H11.9C12.784 4.5 13.5 5.216 13.5 6.1V12.4C13.5 13.284 12.784 14 11.9 14H9.6C8.716 14 8 13.284 8 12.4V6.1C8 5.216 8.716 4.5 9.6 4.5ZM12.943 2.594 15.13 3.305C15.971 3.578 16.431 4.481 16.158 5.321L14.75 9.653V6.1C14.75 4.526 13.474 3.25 11.9 3.25H11.102C11.486 2.653 12.236 2.365 12.943 2.594Z"
    />
  </svg>
);
