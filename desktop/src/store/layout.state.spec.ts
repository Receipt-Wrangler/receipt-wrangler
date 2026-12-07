import { TestBed } from "@angular/core/testing";
import { NgxsModule, Store } from "@ngxs/store";
import { LayoutState, LayoutStateInterface, isThemeMode } from "./layout.state";
import { SetThemeMode } from "./layout.state.actions";

describe("LayoutState", () => {
  let store: Store;

  beforeEach(() => {
    TestBed.configureTestingModule({
      imports: [NgxsModule.forRoot([LayoutState])],
    });
    store = TestBed.inject(Store);
  });

  function setLayout(layout: Partial<LayoutStateInterface> | Record<string, unknown>): void {
    store.reset({ ...store.snapshot(), layout });
  }

  it("defaults themeMode to system", () => {
    expect(store.selectSnapshot(LayoutState.themeMode)).toBe("system");
  });

  it.each(["light", "dark", "system"] as const)("stores %s from SetThemeMode", (mode) => {
    store.dispatch(new SetThemeMode(mode));

    expect(store.selectSnapshot(LayoutState.themeMode)).toBe(mode);
  });

  it("leaves the rest of the slice alone", () => {
    setLayout({ isSidebarOpen: true, showProgressBar: false, themeMode: "system" });

    store.dispatch(new SetThemeMode("dark"));

    expect(store.selectSnapshot(LayoutState.isSidebarOpen)).toBe(true);
  });

  // The storage plugin restores a saved slice wholesale, so one saved before themeMode existed has
  // no key at all.
  it("reads a saved slice without themeMode as system", () => {
    setLayout({ isSidebarOpen: true, showProgressBar: false });

    expect(store.selectSnapshot(LayoutState.themeMode)).toBe("system");
  });

  it.each([null, "", "Dark", "sepia", 1])("reads a bogus themeMode (%s) as system", (value) => {
    setLayout({ isSidebarOpen: false, showProgressBar: false, themeMode: value });

    expect(store.selectSnapshot(LayoutState.themeMode)).toBe("system");
  });

  it("isThemeMode accepts only the three modes", () => {
    expect(["system", "light", "dark"].every(isThemeMode)).toBe(true);
    expect([undefined, null, "DARK", "auto", {}].some(isThemeMode)).toBe(false);
  });
});
