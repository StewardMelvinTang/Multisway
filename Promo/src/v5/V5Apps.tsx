import React from "react";
import { AbsoluteFill } from "remotion";
import type { Kind } from "../stage/apps";
import { RealLook } from "../explore/real/look";
import { WindowDetail } from "../stage/Window";
import { MacbookInterface } from "./Stage3D";
import { LOOK } from "./V5Switch";
import { BrowserWin, ChatWin, Win } from "./win";
import { WORLDS } from "./worlds";

// Composition `v5-apps`: not a scene of the film. Windows of the stand-in apps on the MacBook's desktop, flat, at the sizes the film uses, to look at
// their layout: `--props '{"wins":[["gallery",560,24,880,900]]}'` (app, x, y, width, height). "folder" and "chatwin" are v5's own two.
export type V5AppsProps = { wins: [string, number, number, number, number][] };

export const V5Apps: React.FC<V5AppsProps> = ({ wins }) => (
  <WindowDetail.Provider value>
    <RealLook.Provider value={LOOK}>
      <AbsoluteFill>
        <MacbookInterface app="Finder" world={WORLDS.A}>
          {wins.map(([kind, x, y, w, h], i) => {
            const rect = { x, y, w, h }, z = 10 + i, focused = i === wins.length - 1;
            if (kind === "folder") return <BrowserWin key={i} rect={rect} z={z} focused={focused} />;
            if (kind === "chatwin") return <ChatWin key={i} rect={rect} z={z} focused={focused} list={1} lines={312} />;
            return <Win key={i} kind={kind as Kind} rect={rect} z={z} focused={focused} />;
          })}
        </MacbookInterface>
      </AbsoluteFill>
    </RealLook.Provider>
  </WindowDetail.Provider>
);
