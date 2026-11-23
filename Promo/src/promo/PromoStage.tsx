import React from "react";
import { AbsoluteFill } from "remotion";
import { C } from "../theme";
import { Screen } from "../stage/Screen";
import { Keycaps, type KeyEvent } from "../stage/Overlays";

// The promo is 1920×1080: captions in a band at the top, the desktop below it as a floating display.
export const PROMO = { width: 1920, height: 1080, fps: 30 };
export const DESK = { w: 1440, h: 900 };
export const DEVICE = { scale: 0.86, x: (1920 - 1440 * 0.86) / 2, y: 268 };

export const PromoBackground: React.FC = () => (
  <AbsoluteFill
    style={{
      background: [
        "radial-gradient(ellipse 55% 40% at 50% 8%, rgba(74,125,224,0.30), transparent 70%)",
        "radial-gradient(ellipse 60% 50% at 50% 110%, rgba(61,112,214,0.22), transparent 70%)",
        `linear-gradient(180deg, ${C.ink900} 0%, ${C.ink950} 100%)`,
      ].join(","),
    }}
  />
);

export const PromoStage: React.FC<{
  app: string;
  camera?: { zoom: number; x: number; y: number };
  keys?: KeyEvent[];
  opacity?: number;
  scale?: number;
  children: React.ReactNode;
}> = ({ app, camera, keys = [], opacity = 1, scale = 1, children }) => {
  const w = DESK.w * DEVICE.scale;
  const h = DESK.h * DEVICE.scale;
  return (
    <AbsoluteFill style={{ opacity }}>
      <div
        style={{
          position: "absolute",
          left: DEVICE.x,
          top: DEVICE.y,
          width: w,
          height: h,
          borderRadius: 18,
          overflow: "hidden",
          scale: String(scale),
          boxShadow: "0 0 0 1px rgba(255,255,255,0.12), 0 40px 120px rgba(0,0,0,0.6), 0 12px 40px rgba(0,0,0,0.4)",
        }}
      >
        <Screen w={DESK.w} h={DESK.h} scale={DEVICE.scale} app={app} camera={camera}>
          {children}
        </Screen>
      </div>
      <Keycaps events={keys} bottom={1080 - (DEVICE.y + h) + 36} />
    </AbsoluteFill>
  );
};
