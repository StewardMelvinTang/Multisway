import React from "react";

// The realistic desktop of the style exploration. When a `Look` is provided, the shared stage
// (stage/Window, stage/Screen, stage/apps, stage/Overlays, launch/space) draws macOS 26 as it looks
// on a real Mac instead of the launch cut's stand-ins: the system font, real text inside the
// windows, coloured window controls, a solid-colour desktop and flat app icons. Without a Look
// (the launch cut, the promo and the page loops) nothing changes.

export type Appearance = "light" | "dark";

export type Look = {
  /** The Mac's appearance setting: windows, menus and Multisway's bars follow it. */
  appearance: Appearance;
  /** A solid desktop colour (System Settings › Wallpaper › Colors). */
  wallpaper: string;
  /**
   * The desktop picture as sidebars and frosted bars let it through (mac.tsx, `DeskGlass`): two small blurred files, `<src>-soft.jpg` and
   * `<src>-tint.jpg`, and the desk's size in points. Without it those surfaces are a plain light grey.
   */
  desk?: { src: string; w: number; h: number };
  /** Menu bar text: light on a dark desktop, dark on a light one. Worked out from `wallpaper` if left out. */
  menuText?: "light" | "dark";
  /** The Mac's accent colour (selection, Multisway's selection bar, zone highlight). */
  accent?: string;
  /** Click rings round the pointer, as screen-recording tools add them. */
  clickRing?: boolean;
  /** Shadows under windows: 1 as macOS draws them. */
  shadow?: number;
  /**
   * How the screen is framed while it is not a device: "bezel" (a display's black border, as in the
   * launch cut) or "plain" (the screen alone with rounded corners, as a screen recording is shown).
   * A plain screen still grows its bezel when it becomes a laptop or a monitor.
   */
  frame?: "bezel" | "plain";
  /** The plain screen's shadow (CSS box-shadow). */
  screenShadow?: string;
  /**
   * Keep the launch cut's own stage round the realistic interface: its wallpaper, the display's
   * bezel, shell and coloured light, the shaded laptop and monitor, and its marks on the screen
   * (the outline round the buried window, the tabs lighting up, the touch ripples). Only the
   * interface itself (windows, menu bar, Multisway's bars, icons, pointer) is realistic.
   */
  launchStage?: boolean;
  /**
   * Lay out window content at fractional positions instead of whole points. Off (undefined) for every
   * composition but the studio cut, whose windows resize while they travel: whole-point rounding
   * there makes their content step while the frame glides.
   */
  subpixel?: boolean;
  /**
   * The chat's longest message line, in points. Off (undefined) for every composition but the studio
   * cut, whose chat window is resized between 480 and 576 points wide while it is on screen: with
   * its lines capped at the narrowest width's measure they wrap the same at every width in that
   * range, so the messages never re-wrap while the window moves.
   */
  chatMeasure?: number;
};

export const RealLook = React.createContext<Look | null>(null);
export const useLook = () => React.useContext(RealLook);
/** Rounds a layout position to whole points, unless the look asks for sub-pixel layout. */
export const useSnap = () => (React.useContext(RealLook)?.subpixel ? (v: number) => v : Math.round);
/** True when the stage round the screen is the realistic one too (not the launch cut's). */
export const realStage = (look: Look | null) => look !== null && !look.launchStage;

/** Relative luminance of a #rrggbb colour, 0…1. */
export function luminance(hex: string): number {
  const n = parseInt(hex.replace("#", "").slice(0, 6), 16);
  const c = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}

export const menuTextOf = (look: Look) => look.menuText ?? (luminance(look.wallpaper) > 0.32 ? "dark" : "light");

export const SYSTEM_BLUE = { light: "#0088FF", dark: "#0091FF" };

/** The CSS variables the shared stage reads (theme.ts): fonts and Multisway's overlay colours. */
export function varsOf(look: Look): React.CSSProperties {
  const dark = look.appearance === "dark";
  const accent = look.accent ?? SYSTEM_BLUE[look.appearance];
  return {
    "--ui-font": 'system-ui, "Helvetica Neue", sans-serif',
    "--mono-font": 'Menlo, "JetBrains Mono", monospace',
    "--ms-accent": accent,
    "--ms-fg": dark ? "255 255 255" : "0 0 0",
    "--ms-strip": dark ? "rgba(44,44,46,0.82)" : "rgba(246,246,246,0.86)",
    "--ms-material": dark ? "rgba(48,48,50,0.80)" : "rgba(250,250,250,0.82)",
    "--ms-material-stroke": dark ? "rgba(255,255,255,0.14)" : "rgba(0,0,0,0.10)",
    "--ms-separator": dark ? "rgba(255,255,255,0.12)" : "rgba(0,0,0,0.10)",
    "--ms-menu": dark ? "rgba(40,40,42,0.97)" : "rgba(246,246,246,0.97)",
    fontFamily: 'system-ui, "Helvetica Neue", sans-serif',
  } as React.CSSProperties;
}

/**
 * Wrap a scene in this to draw the realistic desktop. `vars` (default on) sets the system font and
 * the interface colours for the whole frame; off, only the screens get them (launch/space.tsx sets
 * them on each display), so captions and cards outside the screens keep their own fonts.
 */
export const RealRoot: React.FC<{ look: Look; children: React.ReactNode; style?: React.CSSProperties; vars?: boolean }> = ({ look, children, style, vars = true }) => (
  <RealLook.Provider value={look}>
    <div style={{ position: "absolute", inset: 0, ...(vars ? varsOf(look) : {}), ...style }}>{children}</div>
  </RealLook.Provider>
);
