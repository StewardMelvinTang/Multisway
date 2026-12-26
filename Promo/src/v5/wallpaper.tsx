import React from "react";
import { getInputProps, Img, staticFile } from "remotion";
import { useLook } from "../explore/real/look";

// The desktop picture of version 5's screens: one still image per screen shape, made for the film. First sun on two
// snowy peaks over a lake: the Teton Range in Wyoming, rendered by us from the US Geological Survey's laser scans of the ground (public domain;
// THIRD-PARTY.md). At its upper edge the sky is a little deeper than below, so that the menu bar's white text and the light glass of the bars
// both stand out.

/**
 * The colour under the picture until it is loaded: the sky's at its upper edge. The menu bar takes its white text from it, as macOS does over a
 * picture that is not light there.
 */
export const WALLPAPER = "#7687C7";

const FILES = {
  /** 2880 x 1892, for the MacBook's 1440 x 946 pt desktop. */
  macbook: "studio/wallpaper/macbook11.jpg",
  /** 3200 x 1800, for the Studio Display's 16:9 desktop: the same place, framed for its shape. */
  studio: "studio/wallpaper/studio11.jpg",
};
/**
 * The large display is drawn at 0.61 of its layout, and the browser shrinks a screen without filtering (plates.tsx, `PlateScreen`): the picture's
 * single trees sparkled while the camera drifted. So the files are softened by that much beforehand: the one above
 * for a film with 2 px a point (4K), this one, 1600 x 900, for 1 px a point (Full HD).
 */
const STUDIO_HD = "studio/wallpaper/studio11-hd.jpg";
export type WallpaperId = keyof typeof FILES;
/** The same pictures out of focus, for sidebars and frosted bars (explore/real/mac.tsx, `DeskGlass`), and the desks they fill, in points. */
export const DESK_GLASS = {
  macbook: { src: "studio/wallpaper/macbook11", w: 1440, h: 946 },
  studio: { src: "studio/wallpaper/studio11", w: 2048, h: 1152 },
};

/**
 * Another picture for a trial, without touching the film: `--props '{"wall":"lake"}'` takes wallpaper/try/lake-macbook.jpg and
 * lake-studio.jpg.
 */
const TRY = (getInputProps() as { wall?: string }).wall;
const fileOf = (screen: WallpaperId) =>
  TRY ? `studio/wallpaper/try/${TRY}-${screen}.jpg` : screen === "studio" && window.devicePixelRatio < 1.5 ? STUDIO_HD : FILES[screen];

/**
 * Fills its (positioned, clipped) parent, the screen's whole desktop: put it first in it, so the menu bar
 * and the windows are drawn over it. An `<Img>`, not a CSS background: a frame is taken only once it is
 * decoded. Only version 5's look has the picture; a desktop of any other colour stays flat.
 */
export const Wallpaper: React.FC<{ screen: WallpaperId }> = ({ screen }) => {
  const look = useLook();
  if (look?.wallpaper !== WALLPAPER) return null;
  return <Img src={staticFile(fileOf(screen))} style={{ position: "absolute", left: 0, top: 0, width: "100%", height: "100%", maxWidth: "none", objectFit: "cover", pointerEvents: "none" }} />;
};
