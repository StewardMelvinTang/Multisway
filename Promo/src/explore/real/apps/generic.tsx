import React from "react";
import type { AppProps } from "../RealWindow";
import { APPS } from "../../../stage/apps";
import { Toolbar, TOOLBAR, usePal } from "../mac";

// Placeholder for an app not drawn yet: its toolbar and title only.
export const GenericApp: React.FC<AppProps> = ({ focused, kind }) => {
  const pal = usePal();
  return (
    <>
      <Toolbar focused={focused} title={APPS[kind].title} />
      <div style={{ position: "absolute", left: 0, right: 0, top: TOOLBAR, bottom: 0, background: pal.bg }} />
    </>
  );
};
