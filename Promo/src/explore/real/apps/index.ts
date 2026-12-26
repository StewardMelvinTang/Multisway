import type React from "react";
import type { Kind } from "../../../stage/apps";
import type { AppProps } from "../RealWindow";
import { PdfApp } from "./pdf";
import { BrowserApp } from "./browser";
import { NotesApp } from "./notes";
import { TerminalApp } from "./terminal";
import { MailApp } from "./mail";
import { SheetApp } from "./sheet";
import { ChatApp } from "./chat";
import { CalendarApp } from "./calendar";
import { CodeApp } from "./code";
import { GalleryApp } from "./gallery";
import { PlayerApp } from "./player";
import { MapApp } from "./map";
import { DesignApp } from "./design";
import { AssistantApp } from "./assistant";

// One realistic view per stand-in app of the launch cut, each in its own file.
export const APP_VIEWS: Record<Kind, React.FC<AppProps>> = {
  pdf: PdfApp,
  browser: BrowserApp,
  notes: NotesApp,
  terminal: TerminalApp,
  mail: MailApp,
  sheet: SheetApp,
  chat: ChatApp,
  calendar: CalendarApp,
  code: CodeApp,
  gallery: GalleryApp,
  player: PlayerApp,
  map: MapApp,
  design: DesignApp,
  assistant: AssistantApp,
};
