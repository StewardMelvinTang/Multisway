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
// A CSS variable with the original colour as its fallback (see FONT below).
export const ACCENT = `var(--ms-accent, ${C.blue400})`;

export const UI = {
  windowChrome: "#1F2738",
  windowBorder: "rgba(255,255,255,0.09)",
  titleFocused: "rgba(244,247,251,0.86)",
  titleBlurred: "rgba(244,247,251,0.42)",
  // The overlay colours below are CSS variables with the original values as fallbacks, so the
  // style exploration can draw Multisway's pill and tab bar in the light appearance too.
  material: "var(--ms-material, rgba(38,45,60,0.74))",
  materialStroke: "var(--ms-material-stroke, rgba(255,255,255,0.12))",
  strip: "var(--ms-strip, rgba(34,42,58,0.80))",
  primary: (a: number) => `rgb(var(--ms-fg, 244 247 251) / ${a})`,
  separator: "var(--ms-separator, rgba(255,255,255,0.14))",
};

// Both are CSS variables with the original fonts as fallbacks: the launch cut, promo and loops never
// set the variables, so they render as before. The style exploration (src/explore) sets them to the
// Mac's own fonts for its realistic desktop.
export const FONT = 'var(--ui-font, "Inter Variable", "Inter", sans-serif)';
export const MONO = 'var(--mono-font, "JetBrains Mono", monospace)';
