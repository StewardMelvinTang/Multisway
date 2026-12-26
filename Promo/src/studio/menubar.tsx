import React from "react";
import { MenuBarGlyph } from "../stage/Screen";
import { menuTextOf, type Look } from "../explore/real/look";

// The macOS 26 menu bar of the studio cut (forked from src/explore/real/menubar.tsx). The MacBook's
// camera notch is part of the device plate now, so the bar leaves a gap of the notch's width in its
// middle, as macOS does: the menus stay left of it and the status items right of it, and a left
// cluster that would run under the notch is cut off before it (`maxLeft`).

const MENUS: Record<string, string[]> = {
  Mail: ["File", "Edit", "View", "Mailbox", "Message", "Format", "Window", "Help"],
  Calendar: ["File", "Edit", "View", "Window", "Help"],
  Terminal: ["Shell", "Edit", "View", "Window", "Help"],
  Browser: ["File", "Edit", "View", "History", "Bookmarks", "Window", "Help"],
};
const DEFAULT = ["File", "Edit", "View", "Window", "Help"];

const Wifi: React.FC<{ c: string }> = ({ c }) => (
  <svg width="17" height="13" viewBox="0 0 17 13" style={{ display: "block" }}>
    <path d="M8.5 12.2l2.3-2.6a3.3 3.3 0 0 0-4.6 0z" fill={c} />
    <path d="M3.9 7.3a6.5 6.5 0 0 1 9.2 0M1.4 4.6a10 10 0 0 1 14.2 0" fill="none" stroke={c} strokeWidth="1.7" strokeLinecap="round" />
  </svg>
);

const Battery: React.FC<{ c: string }> = ({ c }) => (
  <svg width="27" height="13" viewBox="0 0 27 13" style={{ display: "block" }}>
    <rect x="0.75" y="0.75" width="22.5" height="11.5" rx="3.4" fill="none" stroke={c} strokeOpacity="0.45" strokeWidth="1.2" />
    <rect x="2.6" y="2.6" width="15" height="7.8" rx="1.8" fill={c} />
    <path d="M24.8 4.6v3.8c.8-.3 1.3-1 1.3-1.9s-.5-1.6-1.3-1.9z" fill={c} fillOpacity="0.45" />
  </svg>
);

const Toggles: React.FC<{ c: string }> = ({ c }) => (
  <svg width="16" height="14" viewBox="0 0 16 14" style={{ display: "block" }}>
    <rect x="1" y="1" width="14" height="5" rx="2.5" fill="none" stroke={c} strokeWidth="1.3" />
    <circle cx="12.4" cy="3.5" r="1.5" fill={c} />
    <rect x="1" y="8" width="14" height="5" rx="2.5" fill="none" stroke={c} strokeWidth="1.3" />
    <circle cx="3.6" cy="10.5" r="1.5" fill={c} />
  </svg>
);

/**
 * `width` is the desk's width in points; `notch` the width in points of what sits in the bar's
 * middle, the camera notch or the Dynamic Island (0 for a display
 * without one). Items are laid out as on a Mac: menus from the left, status items from the right.
 */
export const StudioMenuBar: React.FC<{ look: Look; app: string; height: number; width: number; notch: number; clear?: number }> = ({ look, app, height, width, notch, clear = 12 }) => {
  const light = menuTextOf(look) === "light";
  const c = light ? "rgba(255,255,255,0.94)" : "rgba(0,0,0,0.84)";
  const menus = MENUS[app] ?? DEFAULT;
  // Each cluster stays `clear` points clear of the notch (or of the Dynamic Island, see Stage.tsx).
  const half = notch > 0 ? (width - notch) / 2 - clear : width / 2;
  const row: React.CSSProperties = { position: "absolute", top: 0, height, display: "flex", alignItems: "center", gap: 19, overflow: "hidden", whiteSpace: "nowrap" };
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        width,
        height,
        zIndex: 1000,
        fontFamily: 'system-ui, "Helvetica Neue", sans-serif',
        fontSize: 13,
        color: c,
        // White text over a picture: a faint, soft shade under it, as macOS lays it, so that it stands out on a cloud too.
        textShadow: light ? "0 0.5px 1.5px rgba(16,22,58,0.22), 0 0 6px rgba(16,22,58,0.34)" : undefined,
      }}
    >
      <div style={{ ...row, left: 20, maxWidth: half - 20 }}>
        <span style={{ fontWeight: 700 }}>{app}</span>
        {menus.map((m) => (
          <span key={m} style={{ fontWeight: 500 }}>
            {m}
          </span>
        ))}
      </div>
      <div style={{ ...row, right: 16, maxWidth: half - 16, justifyContent: "flex-end" }}>
        <MenuBarGlyph size={14} color={c} />
        <Battery c={c} />
        <Wifi c={c} />
        <Toggles c={c} />
        <span style={{ fontWeight: 500, fontVariantNumeric: "tabular-nums" }}>Thu 17 Dec  10:24</span>
      </div>
    </div>
  );
};
