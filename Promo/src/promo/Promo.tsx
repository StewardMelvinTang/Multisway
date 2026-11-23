import React from "react";
import { AbsoluteFill, Series, useCurrentFrame } from "remotion";
import { C, FONT } from "../theme";
import { easeOut, ramp } from "../lib/anim";
import { Lockup } from "../stage/Logo";
import { DEVICE, PromoBackground } from "./PromoStage";
import { Hook, More, MoreFrozen, SCENES, Stacks, TabBarScene, TabDragScene, Zones } from "./scenes";

// The 45 s promo (1920×1080, 30 fps), silent with on-screen captions. Storyboard in Promo/README.md.

const START = {
  hook: 0,
  zones: SCENES.hook,
  stacks: SCENES.hook + SCENES.zones,
  tabBar: SCENES.hook + SCENES.zones + SCENES.stacks,
  tabDrag: SCENES.hook + SCENES.zones + SCENES.stacks + SCENES.tabBar,
  more: SCENES.hook + SCENES.zones + SCENES.stacks + SCENES.tabBar + SCENES.tabDrag,
  end: SCENES.hook + SCENES.zones + SCENES.stacks + SCENES.tabBar + SCENES.tabDrag + SCENES.more,
};
export const PROMO_FRAMES = START.end + SCENES.end;

type Cap = { from: number; to: number; l1: string; l2?: string; l2at?: number };
export const CAPTIONS: Cap[] = [
  { from: 6, to: START.zones - 6, l1: "Your reference keeps getting buried." },
  { from: START.zones + 6, to: START.stacks - 6, l1: "Hold Shift. Drop it in a zone." },
  { from: START.stacks + 6, to: START.tabBar - 6, l1: "Stack windows from any app.", l2: "Switch in place.", l2at: START.stacks + 176 },
  { from: START.tabBar + 6, to: START.tabDrag - 6, l1: "Pill or tab bar.", l2: "Your call.", l2at: START.tabBar + 52 },
  { from: START.tabDrag + 6, to: START.more - 6, l1: "Drag a tab to another zone.", l2: "Changed your mind? Bring it back.", l2at: START.tabDrag + 112 },
  { from: START.more + 6, to: START.end - 6, l1: "12 layouts, or draw your own.", l2: "Resize neighbours together.", l2at: START.more + 106 },
];

const Words: React.FC<{ text: string; at: number; f: number; size: number; color: string; weight: number }> = ({ text, at, f, size, color, weight }) => (
  <div style={{ fontSize: size, color, fontWeight: weight, fontVariationSettings: '"opsz" 32', letterSpacing: "-0.02em", lineHeight: 1.15, whiteSpace: "nowrap" }}>
    {text.split(" ").map((w, i) => {
      const t = ramp(f, at + i * 1.6, at + i * 1.6 + 10, easeOut);
      return (
        <span key={i} style={{ display: "inline-block", opacity: t, translate: `0px ${(1 - t) * 18}px`, marginRight: "0.26em" }}>
          {w}
        </span>
      );
    })}
  </div>
);

const Captions: React.FC = () => {
  const f = useCurrentFrame();
  const cap = CAPTIONS.find((c) => f >= c.from && f < c.to + 10);
  if (!cap) return null;
  const out = ramp(f, cap.to, cap.to + 8);
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        right: 0,
        top: 0,
        height: DEVICE.y,
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        justifyContent: "center",
        gap: 6,
        paddingTop: 10,
        fontFamily: FONT,
        opacity: 1 - out,
        translate: `0px ${-out * 12}px`,
      }}
    >
      <Words text={cap.l1} at={cap.from} f={f} size={64} color={C.mist50} weight={640} />
      {cap.l2 && <Words text={cap.l2} at={cap.l2at ?? cap.from + 12} f={f} size={44} color="rgba(244,247,251,0.62)" weight={520} />}
    </div>
  );
};

const EndCard: React.FC = () => {
  const f = useCurrentFrame();
  const away = ramp(f, 0, 22, easeOut);
  const tag = ramp(f, 70, 84, easeOut);
  const chip = ramp(f, 86, 100, easeOut);
  return (
    <AbsoluteFill>
      <MoreFrozen opacity={1 - away} scale={1 - 0.05 * away} />
      <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontFamily: FONT, gap: 0 }}>
        <div style={{ marginTop: -60 }}>
          <Lockup markT={ramp(f, 16, 62)} wordT={ramp(f, 44, 70, easeOut)} height={132} />
        </div>
        <div style={{ marginTop: 56, fontSize: 46, fontWeight: 520, color: "rgba(244,247,251,0.82)", letterSpacing: "-0.015em", opacity: tag, translate: `0px ${(1 - tag) * 16}px` }}>
          Stack and switch windows on your Mac.
        </div>
        <div
          style={{
            marginTop: 40,
            padding: "14px 30px",
            borderRadius: 999,
            fontSize: 28,
            fontWeight: 600,
            color: C.mist50,
            background: "rgba(106,155,242,0.16)",
            boxShadow: `inset 0 0 0 1.5px ${C.blue400}`,
            opacity: chip,
            translate: `0px ${(1 - chip) * 14}px`,
          }}
        >
          Join the private beta waitlist
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

export const Promo: React.FC = () => (
  <AbsoluteFill style={{ backgroundColor: C.ink950 }}>
    <PromoBackground />
    <Series>
      <Series.Sequence name="Hook" durationInFrames={SCENES.hook}>
        <Hook />
      </Series.Sequence>
      <Series.Sequence name="Zones" durationInFrames={SCENES.zones}>
        <Zones />
      </Series.Sequence>
      <Series.Sequence name="Stacks and the pill" durationInFrames={SCENES.stacks}>
        <Stacks />
      </Series.Sequence>
      <Series.Sequence name="Pill or tab bar" durationInFrames={SCENES.tabBar}>
        <TabBarScene />
      </Series.Sequence>
      <Series.Sequence name="Drag a tab" durationInFrames={SCENES.tabDrag}>
        <TabDragScene />
      </Series.Sequence>
      <Series.Sequence name="Layouts and resizing" durationInFrames={SCENES.more}>
        <More />
      </Series.Sequence>
      <Series.Sequence name="End card" durationInFrames={SCENES.end}>
        <EndCard />
      </Series.Sequence>
    </Series>
    <Captions />
  </AbsoluteFill>
);

/** One promo scene on its own, with the promo's background, for previewing in the Studio. */
export const sceneComposition = (Scene: React.FC): React.FC => {
  const Wrapped: React.FC = () => (
    <AbsoluteFill style={{ backgroundColor: C.ink950 }}>
      <PromoBackground />
      <Scene />
    </AbsoluteFill>
  );
  return Wrapped;
};

export const EndCardScene = EndCard;
