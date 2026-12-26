import React from "react";
import { Img, staticFile } from "remotion";
import { clamp, lerp } from "../lib/motion";

// The photographs of the folder "Coast walk" (folder.tsx): files in a window, one of them in the pointer's hand, and then in the
// assistant's message (explore/real/apps/assistant.tsx). One component draws them everywhere, so a photograph is the same thing at
// every size: the same crop, the same corners, the same hairline. Sources and licences: THIRD-PARTY.md.

/** Every photograph is shown 5 to 4. */
export const RATIO = 1.25;
export const PHOTOS: { name: string; src: string }[] = [
  { name: "Cove", src: "studio/folder/cove.jpg" },
  { name: "Lighthouse", src: "studio/folder/lighthouse.jpg" },
  // (Third, because in the small window only its sky is seen: a blue one, not the boardwalk's white one.)
  { name: "Dunes", src: "studio/folder/dunes.jpg" },
  { name: "Cliffs", src: "studio/folder/cliffs.jpg" },
  { name: "Boardwalk", src: "studio/folder/boardwalk.jpg" },
  { name: "Sea stack", src: "studio/folder/sea-stack.jpg" },
];
/** The one that is dragged: first row, right. */
export const HERO = 1;

/** A photograph's corners at a width (points): rounder when it is larger, but never as round as its size alone would make them. */
export const photoRadius = (w: number) => 4 + 0.05 * w;

/** The width a photograph is laid out at; every other size is a scale of it, so its edges glide by fractions of a point. */
const BASE = 240;

/**
 * A photograph: its middle at (x, y), `w` wide, turned by `turn` degrees. `lift` 0 to 1: lying flat to held in the hand (its shadow
 * drops away and a light rim sets it off from what is behind it). `dim` 0 to 1: how far it is taken (its place in the folder).
 */
export const Photo: React.FC<{ x: number; y: number; w: number; turn?: number; lift?: number; dim?: number; i?: number; opacity?: number }> = ({ x, y, w, turn = 0, lift = 0, dim = 0, i = HERO, opacity = 1 }) => {
  const k = w / BASE;
  const l = clamp(lift, 0, 1.1);
  const p = PHOTOS[i];
  const r = photoRadius(w) / k;
  // Shadows are given in the window's points, whatever the scale.
  const px = (v: number) => `${v / k}px`;
  const flat = 1 - clamp(dim);
  const shadow = [
    `0 0 0 ${px(1.6 * l)} rgba(255,255,255,${0.92 * clamp(l * 2)})`,
    `0 ${px(lerp(1, 4, l))} ${px(lerp(3, 10, l))} rgba(16,26,46,${lerp(0.16, 0.24, l) * flat})`,
    `0 ${px(lerp(2, 18, l))} ${px(lerp(7, 36, l))} rgba(16,26,46,${lerp(0.08, 0.36, l) * flat})`,
  ].join(", ");
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transform: `translate(${x}px, ${y}px) rotate(${turn}deg) scale(${k})`, opacity }}>
      <div style={{ position: "absolute", left: -BASE / 2, top: -BASE / RATIO / 2, width: BASE, height: BASE / RATIO, borderRadius: r, boxShadow: shadow, overflow: "hidden", background: "#E4E7EB" }}>
        <Img src={staticFile(p.src)} style={{ display: "block", width: "100%", height: "100%", maxWidth: "none", objectFit: "cover", opacity: 1 - 0.66 * clamp(dim) }} />
        <div style={{ position: "absolute", inset: 0, borderRadius: "inherit", boxShadow: `inset 0 0 0 ${px(0.75)} rgba(16,26,46,0.12)` }} />
      </div>
    </div>
  );
};
