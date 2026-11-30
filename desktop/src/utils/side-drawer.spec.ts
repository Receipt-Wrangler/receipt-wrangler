import { insetBesideDrawer } from "./side-drawer";

describe("insetBesideDrawer", () => {
  it("returns both edges when the band beside the drawer is wide enough", () => {
    expect(insetBesideDrawer({ contentLeft: 82, width: 400, viewportWidth: 1440 }, 640)).toEqual({
      left: 82,
      right: 400,
    });
  });

  it("treats a band of exactly the minimum width as wide enough", () => {
    const viewportWidth = 82 + 400 + 640;

    expect(insetBesideDrawer({ contentLeft: 82, width: 400, viewportWidth }, 640)).toEqual({
      left: 82,
      right: 400,
    });
    expect(insetBesideDrawer({ contentLeft: 82, width: 400, viewportWidth: viewportWidth - 1 }, 640)).toBeNull();
  });

  it("returns null before the drawer has been measured", () => {
    expect(insetBesideDrawer(null, 640)).toBeNull();
    expect(insetBesideDrawer(undefined, 640)).toBeNull();
    expect(insetBesideDrawer({ contentLeft: 0, width: 0, viewportWidth: 1440 }, 640)).toBeNull();
  });
});
