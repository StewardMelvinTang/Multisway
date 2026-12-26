import React from "react";
import { useLook } from "../explore/real/look";
import { AppSign } from "./appicons";

// Generic stand-in apps. The icons are original glyphs drawn for these scenes: no Apple app
// icons, SF Symbols or third-party artwork.

// The stand-ins after "terminal" appear only in the launch cut (src/launch).
export type Kind = "pdf" | "browser" | "notes" | "terminal" | "mail" | "sheet" | "chat" | "calendar" | "code" | "gallery" | "player" | "map" | "design" | "assistant";

export const APPS: Record<Kind, { title: string; app: string }> = {
  pdf: { title: "Reference.pdf", app: "Viewer" },
  browser: { title: "Docs — example.com", app: "Browser" },
  notes: { title: "Ideas", app: "Notes" },
  terminal: { title: "Terminal", app: "Terminal" },
  mail: { title: "Inbox", app: "Mail" },
  sheet: { title: "Budget", app: "Tables" },
  chat: { title: "Team chat", app: "Chat" },
  calendar: { title: "This week", app: "Calendar" },
  code: { title: "main.swift", app: "Editor" },
  gallery: { title: "Photos", app: "Gallery" },
  player: { title: "Now playing", app: "Player" },
  map: { title: "Route", app: "Atlas" },
  design: { title: "Poster", app: "Canvas" },
  assistant: { title: "Assistant", app: "Assistant" },
};

const BG: Record<Kind, [string, string]> = {
  pdf: ["#F28B6B", "#D9573A"],
  browser: ["#4CC3D3", "#1E8BA6"],
  notes: ["#F7D063", "#E8A92A"],
  terminal: ["#33435F", "#141D30"],
  mail: ["#7C8CF5", "#4B59D6"],
  sheet: ["#5CC98B", "#2C9A60"],
  chat: ["#B58CF2", "#7C4FD0"],
  calendar: ["#F47C8A", "#D8475B"],
  code: ["#4B5A78", "#222C44"],
  gallery: ["#F5B45A", "#E0812E"],
  player: ["#F06FA7", "#C63C7C"],
  map: ["#6FD0A8", "#2F9C7A"],
  design: ["#5FB4F0", "#2E78D0"],
  assistant: ["#A9507F", "#74285A"],
};

export const AppIcon: React.FC<{ kind: Kind; size: number; style?: React.CSSProperties }> = ({ kind, size, style }) => {
  const [a, b] = BG[kind];
  const id = `g-${kind}`;
  // The realistic desktop has a set of its own (appicons.tsx).
  if (useLook() !== null) return <AppSign kind={kind} size={size} style={style} />;
  return (
    <svg width={size} height={size} viewBox="0 0 32 32" style={{ display: "block", flexShrink: 0, ...style }}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={a} />
          <stop offset="1" stopColor={b} />
        </linearGradient>
      </defs>
      <rect x="1" y="1" width="30" height="30" rx="7.5" fill={`url(#${id})`} />
      <rect x="1.25" y="1.25" width="29.5" height="29.5" rx="7.25" fill="none" stroke="rgba(255,255,255,0.22)" strokeWidth="0.5" />
      {kind === "pdf" && (
        <g>
          <path d="M10 7.5h8.5l4.5 4.5v12.5a1 1 0 0 1-1 1H10a1 1 0 0 1-1-1v-16a1 1 0 0 1 1-1z" fill="#FFF7F3" />
          <path d="M18.5 7.5v4.5H23" fill="#F4C3B3" />
          <rect x="11.5" y="15" width="9" height="1.4" rx="0.7" fill="#E07A5C" />
          <rect x="11.5" y="18" width="9" height="1.4" rx="0.7" fill="#EBB3A1" />
          <rect x="11.5" y="21" width="6" height="1.4" rx="0.7" fill="#EBB3A1" />
        </g>
      )}
      {kind === "browser" && (
        <g fill="none" stroke="#F2FBFD" strokeWidth="1.6">
          <circle cx="16" cy="16" r="8.5" />
          <ellipse cx="16" cy="16" rx="3.6" ry="8.5" />
          <path d="M7.8 13.2h16.4M7.8 18.8h16.4" />
        </g>
      )}
      {kind === "notes" && (
        <g>
          <rect x="7.5" y="7" width="17" height="18" rx="2.2" fill="#FFFBEF" />
          <rect x="7.5" y="7" width="17" height="4.2" rx="2.2" fill="#F4C13F" />
          <rect x="10" y="14.2" width="12" height="1.3" rx="0.65" fill="#C9A35A" />
          <rect x="10" y="17.4" width="12" height="1.3" rx="0.65" fill="#D9BE86" />
          <rect x="10" y="20.6" width="8" height="1.3" rx="0.65" fill="#D9BE86" />
        </g>
      )}
      {kind === "terminal" && (
        <g fill="none" stroke="#BFD3F5" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="M9.5 11.5l4.5 4.5-4.5 4.5" />
          <path d="M16.5 21.5h6" />
        </g>
      )}
      {kind === "mail" && (
        <g>
          <rect x="7" y="10" width="18" height="12.5" rx="2.4" fill="#F4F6FF" />
          <path d="M8 11.5l8 6 8-6" fill="none" stroke="#5563DB" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
        </g>
      )}
      {kind === "sheet" && (
        <g>
          <rect x="7.5" y="8" width="17" height="16" rx="2.2" fill="#F3FBF6" />
          <rect x="7.5" y="8" width="17" height="4.4" rx="2.2" fill="#BFE9D0" />
          <path d="M7.5 16.4h17M7.5 20.2h17M13.4 12.4V24M19 12.4V24" stroke="#63B98A" strokeWidth="1" />
        </g>
      )}
      {kind === "chat" && (
        <g>
          <path d="M9.5 9h13a2.5 2.5 0 0 1 2.5 2.5v7a2.5 2.5 0 0 1-2.5 2.5h-6.2l-4.3 3.4V21H9.5A2.5 2.5 0 0 1 7 18.5v-7A2.5 2.5 0 0 1 9.5 9z" fill="#F7F1FF" />
          <rect x="11" y="12.6" width="10" height="1.5" rx="0.75" fill="#9A6FE0" />
          <rect x="11" y="16" width="6.5" height="1.5" rx="0.75" fill="#C6ABF0" />
        </g>
      )}
      {kind === "code" && (
        <g fill="none" stroke="#C9D8F5" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="M13 11l-5 5 5 5M19 11l5 5-5 5" />
        </g>
      )}
      {kind === "gallery" && (
        <g>
          <rect x="7" y="9" width="18" height="14" rx="2.4" fill="#FFF8EE" />
          <circle cx="12" cy="13.6" r="1.8" fill="#F0A64A" />
          <path d="M8.5 21.5l4.6-4.4 3.2 2.8 3-3.4 4.2 5z" fill="#E59A3F" />
        </g>
      )}
      {kind === "player" && (
        <g>
          <circle cx="16" cy="16" r="8.5" fill="#FFF1F7" />
          <path d="M13.6 12.2v7.6l6.4-3.8z" fill="#D2498A" />
        </g>
      )}
      {kind === "map" && (
        <g>
          <path d="M8 10.5l5-2 6 2 5-2v13l-5 2-6-2-5 2z" fill="#F1FBF6" />
          <path d="M13 8.5v13M19 10.5v13" stroke="#7CC9A8" strokeWidth="1.2" />
          <circle cx="16" cy="15" r="2.2" fill="#2F9C7A" />
        </g>
      )}
      {kind === "design" && (
        <g>
          <rect x="8" y="8" width="16" height="16" rx="2.4" fill="#F2F8FF" />
          <circle cx="13.2" cy="13.6" r="3" fill="#F2A65A" />
          <path d="M14 22l5.5-9 4 9z" fill="#3E86DA" />
        </g>
      )}
      {/* A speech bubble with a text cursor in it: one asks in writing. */}
      {kind === "assistant" && (
        <g>
          <path d="M12.2 8h7.6a5.2 5.2 0 0 1 5.2 5.2v2.9a5.2 5.2 0 0 1-5.2 5.2h-3.1l-4.3 3.5v-3.5h-.2A5.2 5.2 0 0 1 7 16.1v-2.9A5.2 5.2 0 0 1 12.2 8z" fill="#FFF3F9" />
          <rect x="11.2" y="11.2" width="1.9" height="6.9" rx="0.95" fill="#8E386C" />
          <rect x="15" y="13.9" width="6" height="1.6" rx="0.8" fill="#D9A3C2" />
        </g>
      )}
      {kind === "calendar" && (
        <g>
          <rect x="7.5" y="8" width="17" height="16.5" rx="2.6" fill="#FFF6F7" />
          <rect x="7.5" y="8" width="17" height="5" rx="2.6" fill="#FFD3D9" />
          <rect x="10.5" y="15.6" width="3" height="3" rx="0.8" fill="#E9A2AC" />
          <rect x="14.6" y="15.6" width="3" height="3" rx="0.8" fill="#E15A6E" />
          <rect x="18.7" y="15.6" width="3" height="3" rx="0.8" fill="#E9A2AC" />
          <rect x="10.5" y="19.7" width="3" height="3" rx="0.8" fill="#E9A2AC" />
          <rect x="14.6" y="19.7" width="3" height="3" rx="0.8" fill="#E9A2AC" />
        </g>
      )}
    </svg>
  );
};
