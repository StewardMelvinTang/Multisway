import React from "react";
import { MenuBarGlyph } from "../../stage/Screen";
import { menuTextOf, type Look } from "./look";

// The menu bar of the current macOS: clear, no strip of its own, only text and status items over the desktop, dark on
// a light desktop and light on a dark one. The Apple menu is left out (no Apple artwork in these
// scenes), so the bar starts with the app's name.

const MENUS: Record<string, string[]> = {
  Mail: ["File", "Edit", "View", "Mailbox", "Message", "Format", "Window", "Help"],
  Calendar: ["File", "Edit", "View", "Window", "Help"],
  Terminal: ["Shell", "Edit", "View", "Window", "Help"],
  Finder: ["File", "Edit", "View", "Go", "Window", "Help"],
  Assistant: ["File", "Edit", "View", "Chat", "Window", "Help"],
  Browser: ["File", "Edit", "View", "History", "Bookmarks", "Window", "Help"],
};

const DEFAULT = ["File", "Edit", "View", "Window", "Help"];

// The status glyphs, solid and a little heavier than the text, as the system draws them now.
const Wifi: React.FC<{ c: string }> = ({ c }) => (
  <svg width="18" height="13" viewBox="0 0 18 13" style={{ display: "block" }}>
    <path d="M9 12.4l2.5-2.8a3.6 3.6 0 0 0-5 0z" fill={c} />
    <path d="M4.3 7.4a6.8 6.8 0 0 1 9.4 0M1.5 4.5a10.8 10.8 0 0 1 15 0" fill="none" stroke={c} strokeWidth="2" strokeLinecap="butt" />
  </svg>
);

const Battery: React.FC<{ c: string }> = ({ c }) => (
  <svg width="27" height="13" viewBox="0 0 27 13" style={{ display: "block" }}>
    <rect x="0.5" y="0.5" width="23" height="12" rx="4" fill={c} fillOpacity="0.38" />
    <path d="M4.5 0.5H18v12H4.5a4 4 0 0 1-4-4v-4a4 4 0 0 1 4-4z" fill={c} />
    <path d="M24.8 4.5v4c.9-.3 1.5-1.1 1.5-2s-.6-1.7-1.5-2z" fill={c} fillOpacity="0.45" />
  </svg>
);

const Toggles: React.FC<{ c: string }> = ({ c }) => (
  <svg width="16" height="14" viewBox="0 0 16 14" style={{ display: "block" }}>
    <path fillRule="evenodd" d="M3.5 0.6h9a3 3 0 0 1 0 6h-9a3 3 0 0 1 0-6zM12.4 1.9a1.7 1.7 0 1 0 0 3.4a1.7 1.7 0 0 0 0-3.4z" fill={c} />
    <rect x="1.1" y="8" width="13.8" height="4.8" rx="2.4" fill="none" stroke={c} strokeWidth="1.3" />
    <circle cx="3.6" cy="10.4" r="1.5" fill={c} />
  </svg>
);

export const RealMenuBar: React.FC<{ look: Look; app: string; height: number }> = ({ look, app, height }) => {
  const light = menuTextOf(look) === "light";
  const c = light ? "rgba(255,255,255,0.94)" : "rgba(0,0,0,0.84)";
  const menus = MENUS[app] ?? DEFAULT;
  return (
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
        padding: "0 16px 0 20px",
        gap: 19,
        fontFamily: 'system-ui, "Helvetica Neue", sans-serif',
        fontSize: 13,
        color: c,
        textShadow: light ? "0 0 3px rgba(0,0,0,0.22)" : undefined,
        whiteSpace: "nowrap",
      }}
    >
      <span style={{ fontWeight: 700 }}>{app}</span>
      {menus.map((m) => (
        <span key={m} style={{ fontWeight: 500 }}>
          {m}
        </span>
      ))}
      <span style={{ flex: 1 }} />
      <MenuBarGlyph size={14} color={c} />
      <Battery c={c} />
      <Wifi c={c} />
      <Toggles c={c} />
      <span style={{ fontWeight: 500, fontVariantNumeric: "tabular-nums" }}>Thu 17 Dec  10:24</span>
    </div>
  );
};
