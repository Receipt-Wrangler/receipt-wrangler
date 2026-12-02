/**
 * The band a right-hand side drawer covers, as the drawer measures it: where the
 * content area starts (the left sidebar's edge), the drawer's rendered width,
 * and the viewport's width.
 */
export interface SideDrawerOccupied {
  contentLeft: number;
  width: number;
  viewportWidth: number;
}

/** How far in from each edge something must sit to stay beside the drawer. */
export interface SideDrawerInset {
  left: number;
  right: number;
}

/**
 * Keeps something between the left sidebar and the drawer, or returns null when
 * the band left between them is narrower than `minWidth` — on a screen that
 * narrow the drawer already covers the content, and the user closes it instead.
 */
export function insetBesideDrawer(
  occupied: SideDrawerOccupied | null | undefined,
  minWidth: number,
): SideDrawerInset | null {
  if (!occupied || occupied.width <= 0) {
    return null;
  }

  const band = occupied.viewportWidth - occupied.contentLeft - occupied.width;

  return band >= minWidth ? { left: occupied.contentLeft, right: occupied.width } : null;
}
