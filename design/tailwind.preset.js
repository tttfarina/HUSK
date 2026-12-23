// Tailwind preset over tokens.css (import tokens.css first). The values live only in tokens.css.
const v = (name) => `var(--${name})`;
const category = (name) => ({ DEFAULT: v(name), wash: v(`${name}-wash`) });

export default {
  theme: {
    colors: {
      transparent: "transparent", current: "currentColor",
      bg: v("bg"), surface: { DEFAULT: v("surface"), muted: v("surface-muted") },
      ink: { DEFAULT: v("ink"), 2: v("ink-2") }, line: v("line"), control: v("control"),
      accent: { DEFAULT: v("accent"), on: v("on-accent"), soft: v("accent-soft"), ink: v("accent-ink") },
      shopping: category("shopping"), housework: category("housework"),
      work: category("work"), other: category("other"),
      energy: { low: v("energy-low"), gentle: v("energy-gentle"), full: v("energy-full") },
    },
    spacing: { 0: "0", px: "1px", 1: v("s-1"), 2: v("s-2"), 3: v("s-3"), 4: v("s-4"), 5: v("s-5"), 6: v("s-6"), 7: v("s-7"), 8: v("s-8") },
    borderRadius: { none: "0", s: v("r-s"), m: v("r-m"), l: v("r-l"), full: v("r-full") },
    fontFamily: { sans: v("font") },
    fontWeight: { light: v("w-light"), normal: v("w-regular"), medium: v("w-medium") },
    fontSize: {
      caption: [v("t-caption"), v("lh-body")], small: [v("t-small"), v("lh-body")], body: [v("t-body"), v("lh-body")],
      lead: [v("t-lead"), v("lh-tight")], title: [v("t-title"), v("lh-tight")], display: [v("t-display"), v("lh-tight")],
    },
    boxShadow: { none: "none" },
    extend: {
      minHeight: { tap: v("tap") }, minWidth: { tap: v("tap") }, strokeWidth: { fine: "1.5" },
      transitionTimingFunction: { calm: v("ease") }, transitionDuration: { fast: v("d-fast"), base: v("d-base") },
    },
  },
};
