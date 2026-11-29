import React from "react";
import { AbsoluteFill, staticFile, useVideoConfig } from "remotion";
import { Audio } from "@remotion/media";
import { CameraMotionBlur } from "@remotion/motion-blur";
import { C } from "../theme";
import { ease, tween } from "../lib/motion";
import { BASE_FPS, useT } from "../lib/time";
import { Backdrop } from "../stage/Fx";
import { OPEN, Opening } from "./opening";
import { P, Product } from "./product";
import { F, Features } from "./features";
import { E, EndCard } from "./end";

// The promo: 1920×1080 at 60 fps, about 80 s, cut to "Funkee Monkeee" by Michael Ramir C. (Mixkit,
// 120 BPM). Timings are in T (30 fps frames) and land on the music's beats (src/lib/time.ts).
// Sections: Opening (bars 1–6) → Product (7–28) → Features and displays (29–36) → End card (37–40).

export const PROMO_FPS = 60;
export const PROMO_T = E.end;
export const PROMO_FRAMES = Math.ceil((PROMO_T * PROMO_FPS) / BASE_FPS);
/** Not in Git (Mixkit's terms don't allow sharing the file itself): fetch it with scripts/fetch-music.sh. */
export const MUSIC = "music/funkee-monkeee-mixkit-1140.mp3";

/** Motion blur only during whip moves; elsewhere UI text stays sharp. */
const Blur: React.FC<{ t: number; from: number; to: number; children: React.ReactNode }> = ({ t, from, to, children }) =>
  t >= from && t <= to ? (
    <CameraMotionBlur samples={8} shutterAngle={200}>
      {children}
    </CameraMotionBlur>
  ) : (
    <>{children}</>
  );

export const Promo: React.FC = () => {
  const t = useT();
  const { fps } = useVideoConfig();
  return (
    <AbsoluteFill style={{ backgroundColor: C.ink950 }}>
      <Backdrop t={t} />
      <Product />
      <Blur t={t} from={F.start - 1} to={F.start + 16}>
        <Features />
      </Blur>
      <EndCard />
      <Blur t={t} from={OPEN.push} to={OPEN.flyEnd}>
        <Opening />
      </Blur>
      <Audio
        src={staticFile(MUSIC)}
        volume={(frame) => {
          const time = (frame * BASE_FPS) / fps;
          return 0.92 * (1 - tween(time, PROMO_T - 75, PROMO_T, ease.inOutCubic));
        }}
      />
    </AbsoluteFill>
  );
};

export { P };
