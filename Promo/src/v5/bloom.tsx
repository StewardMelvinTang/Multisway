import React from "react";
import { Img, staticFile } from "remotion";
import { matrix3d, multiply, rectToQuad, type Mat3, type Quad } from "./homography";

// A little bloom: the light of a lit screen that a lens spreads over the screen's black border and the studio round it.
//
// It is a picture of that light alone, added to the film where the devices are drawn, so everything that lies in front of the
// device (windows off the screen, the fan, captions, chips) covers it, and the screen's own area is black in it: nothing on a screen changes.

/** The screens' light: the desk it is drawn for (points; the picture has 1.5 px a point), and how far the picture reaches beyond it. */
const LIGHT = {
  macbook: { file: "studio/bloom/macbook.png", w: 1440, h: 946, out: 320 },
  studio: { file: "studio/bloom/studio.png", w: 1600, h: 900, out: 432 },
};
type Id = keyof typeof LIGHT;
const box = (id: Id): React.CSSProperties => ({ position: "absolute", left: 0, top: 0, width: LIGHT[id].w + 2 * LIGHT[id].out, height: LIGHT[id].h + 2 * LIGHT[id].out, maxWidth: "none", pointerEvents: "none" });

/** Round the stage's MacBook, in its screen's plane (desk points). */
export const StageBloom: React.FC = () => (
  <Img src={staticFile(LIGHT.macbook.file)} style={{ ...box("macbook"), transform: `translate(${-LIGHT.macbook.out}px, ${-LIGHT.macbook.out}px)`, mixBlendMode: "plus-lighter" }} />
);

const Placed: React.FC<{ id: Id; quad: Quad; blend?: React.CSSProperties["mixBlendMode"] }> = ({ id, quad, blend }) => {
  const { file, w, h, out } = LIGHT[id];
  const at: Mat3 = multiply(rectToQuad(w, h, quad), [1, 0, -out, 0, 1, -out, 0, 0, 1]);
  return <Img src={staticFile(file)} style={{ ...box(id), transformOrigin: "0 0", transform: matrix3d(at), mixBlendMode: blend }} />;
};

/**
 * Round the screens of a rendered move, from their corners in the film's frame. With two devices the light of each stays off the other's screen: the
 * monitor's is painted out, and on the MacBook's lid (`lid`, its outline in the film's frame, and the corner's share of its width), which stands in front
 * of the monitor, there is only its own.
 */
export const PlateBloom: React.FC<{ macbook: Quad; studio?: Quad; lid?: { quad: Quad; w: number; h: number; corner: number; x: number; y: number; scale: number } }> = ({ macbook, studio, lid }) => {
  if (!studio) return <Placed id="macbook" quad={macbook} blend="plus-lighter" />;
  const S = LIGHT.studio, M = LIGHT.macbook;
  return (
    <div style={{ position: "absolute", inset: 0, overflow: "hidden", isolation: "isolate", mixBlendMode: "plus-lighter", background: "#000" }}>
      <Placed id="studio" quad={studio} />
      <Placed id="macbook" quad={macbook} blend="plus-lighter" />
      <div style={{ position: "absolute", left: 0, top: 0, width: S.w, height: S.h, background: "#000", transformOrigin: "0 0", transform: matrix3d(rectToQuad(S.w, S.h, studio)) }} />
      {lid && (
        <div style={{ position: "absolute", left: 0, top: 0, width: lid.w, height: lid.h, borderRadius: `${lid.corner}px ${lid.corner}px 0 0`, overflow: "hidden", background: "#000", transformOrigin: "0 0", transform: matrix3d(rectToQuad(lid.w, lid.h, lid.quad)) }}>
          <Img src={staticFile(M.file)} style={{ ...box("macbook"), transformOrigin: "0 0", transform: `translate(${lid.x}px, ${lid.y}px) scale(${lid.scale}) translate(${-M.out}px, ${-M.out}px)` }} />
        </div>
      )}
    </div>
  );
};
