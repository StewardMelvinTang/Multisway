import React from "react";

// Generic stand-in apps. The icons are original glyphs drawn for these scenes: no Apple app
// icons, SF Symbols or third-party artwork.

export type Kind = "pdf" | "browser" | "notes" | "terminal";

export const APPS: Record<Kind, { title: string; app: string }> = {
  pdf: { title: "Reference.pdf", app: "Viewer" },
  browser: { title: "Docs — example.com", app: "Browser" },
  notes: { title: "Ideas", app: "Notes" },
  terminal: { title: "Terminal", app: "Terminal" },
};

const BG: Record<Kind, [string, string]> = {
  pdf: ["#F28B6B", "#D9573A"],
  browser: ["#4CC3D3", "#1E8BA6"],
  notes: ["#F7D063", "#E8A92A"],
  terminal: ["#33435F", "#141D30"],
};

export const AppIcon: React.FC<{ kind: Kind; size: number; style?: React.CSSProperties }> = ({ kind, size, style }) => {
  const [a, b] = BG[kind];
  const id = `g-${kind}`;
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
    </svg>
  );
};
