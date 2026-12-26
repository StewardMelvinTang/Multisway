import React from "react";
import { Launch, type LaunchProps } from "./Launch";
import { RealRoot, type Look } from "../explore/real/look";

// The launch cut exactly as it is (camera, captions, title, hints, end card, music and effects),
// with the realistic macOS interface on its screens: real windows with real text in the system
// font, the macOS menu bar and pointer, and Multisway's pill and tab bar in the light appearance.
// Everything round the screens is the launch cut's own (launchStage): its wallpaper, the display,
// the coloured light, the devices and the marks it draws on the screen.

export const LAUNCH_REAL_LOOK: Look = {
  appearance: "light",
  wallpaper: "#1A2168",
  clickRing: true,
  launchStage: true,
};

export const LaunchReal: React.FC<LaunchProps> = (props) => (
  <RealRoot look={LAUNCH_REAL_LOOK} vars={false}>
    <Launch {...props} />
  </RealRoot>
);
