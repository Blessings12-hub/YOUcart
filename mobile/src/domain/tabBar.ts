// Size of the bottom tab bar. On phones with on-screen buttons (Android back, home, recents) or a home bar (iPhone), the
// system draws over the bottom edge of the app. The bar must grow by that amount (the "bottom inset") and keep its icons
// above it, otherwise the system buttons sit on top of the tabs.
export const TAB_BAR_CONTENT = 58; // icon + label, without any system area

export function tabBarMetrics(bottomInset: number): { height: number; paddingBottom: number } {
  const inset = Number.isFinite(bottomInset) && bottomInset > 0 ? Math.round(bottomInset) : 0;
  return { height: TAB_BAR_CONTENT + inset, paddingBottom: inset > 0 ? inset : 6 };
}
