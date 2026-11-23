// Brand palette from Multisway-Icon-Pack/README.md, plus the dark-appearance UI colours used to
// draw the app's pill and tab bar (modelled on Multisway/Overlays/StackBar.swift).

export const C = {
  ink950: "#0A111E",
  ink900: "#101B2D",
  ink800: "#1A2942",
  ink700: "#263856",
  mist50: "#F4F7FB",
  mist200: "#D3DCE8",
  blue300: "#8DB6FA",
  blue400: "#6A9BF2",
  blue500: "#4A7DE0",
  blue600: "#3D70D6",
  slate400: "#8497B8",
  slate500: "#6C82A8",
  slate700: "#44587C",
} as const;

// The accent stands in for the Mac's accent colour, which the app uses for selection and highlights.
export const ACCENT = C.blue400;

export const UI = {
  windowChrome: "#1F2738",
  windowBorder: "rgba(255,255,255,0.09)",
  titleFocused: "rgba(244,247,251,0.86)",
  titleBlurred: "rgba(244,247,251,0.42)",
  material: "rgba(38,45,60,0.74)",
  materialStroke: "rgba(255,255,255,0.12)",
  strip: "rgba(34,42,58,0.80)",
  primary: (a: number) => `rgba(244,247,251,${a})`,
  separator: "rgba(255,255,255,0.14)",
};

export const FONT = '"Inter Variable", "Inter", sans-serif';
export const MONO = '"JetBrains Mono", monospace';
