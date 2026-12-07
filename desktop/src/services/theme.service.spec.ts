import { TestBed } from "@angular/core/testing";
import { NgxsModule, Store } from "@ngxs/store";
import { ArcElement, Chart } from "chart.js";
import { LayoutState, ThemeMode } from "../store/layout.state";
import { SetThemeMode } from "../store/layout.state.actions";
import { DARK_THEME_CLASS, ThemeService } from "./theme.service";

// Registered here too so the light defaults below are the ones the service will capture.
Chart.register(ArcElement);
const LIGHT_TEXT = Chart.defaults.color;
const LIGHT_ARC_BORDER = Chart.defaults.elements.arc.borderColor;

/** A stand-in for `matchMedia("(prefers-color-scheme: dark)")`, which jsdom does not implement. */
function stubColorScheme(prefersDark: boolean) {
  const listeners = new Set<(event: MediaQueryListEvent) => void>();
  const query = {
    matches: prefersDark,
    addEventListener: vi.fn((_: string, listener: (event: MediaQueryListEvent) => void) =>
      listeners.add(listener)
    ),
    removeEventListener: vi.fn((_: string, listener: (event: MediaQueryListEvent) => void) =>
      listeners.delete(listener)
    ),
  };
  Object.defineProperty(window, "matchMedia", {
    configurable: true,
    writable: true,
    value: vi.fn(() => query),
  });

  return {
    query,
    setPrefersDark(matches: boolean) {
      query.matches = matches;
      listeners.forEach((listener) => listener({ matches } as MediaQueryListEvent));
    },
  };
}

describe("ThemeService", () => {
  const html = document.documentElement;
  let store: Store;

  function createService(): ThemeService {
    TestBed.configureTestingModule({
      imports: [NgxsModule.forRoot([LayoutState])],
    });
    store = TestBed.inject(Store);
    const service = TestBed.inject(ThemeService);
    TestBed.tick();
    return service;
  }

  function setMode(mode: ThemeMode): void {
    store.dispatch(new SetThemeMode(mode));
    TestBed.tick();
  }

  function isDark(): boolean {
    return html.classList.contains(DARK_THEME_CLASS);
  }

  afterEach(() => {
    TestBed.resetTestingModule();
    delete (window as { matchMedia?: unknown }).matchMedia;
    html.classList.remove(DARK_THEME_CLASS);
    html.removeAttribute("data-bs-theme");
    Chart.defaults.color = LIGHT_TEXT;
    Chart.defaults.elements.arc.borderColor = LIGHT_ARC_BORDER;
  });

  describe("without matchMedia (jsdom)", () => {
    it("does not throw, and System reads as light", () => {
      expect(window.matchMedia).toBeUndefined();

      const service = createService();

      expect(service.resolvedTheme()).toBe("light");
      expect(isDark()).toBe(false);
      expect(html.hasAttribute("data-bs-theme")).toBe(false);
    });

    it("still applies an explicit Dark", () => {
      createService();

      setMode("dark");

      expect(isDark()).toBe(true);
      expect(html.getAttribute("data-bs-theme")).toBe("dark");
    });
  });

  it("puts both the class and data-bs-theme on <html> in dark, and removes both in light", () => {
    stubColorScheme(false);
    createService();

    setMode("dark");
    expect(isDark()).toBe(true);
    expect(html.getAttribute("data-bs-theme")).toBe("dark");

    setMode("light");
    expect(isDark()).toBe(false);
    expect(html.hasAttribute("data-bs-theme")).toBe(false);
  });

  it("follows the OS in System mode, live", () => {
    const scheme = stubColorScheme(true);
    const service = createService();

    expect(service.resolvedTheme()).toBe("dark");
    expect(isDark()).toBe(true);

    scheme.setPrefersDark(false);
    TestBed.tick();

    expect(service.resolvedTheme()).toBe("light");
    expect(isDark()).toBe(false);
  });

  it("lets an explicit choice win over the OS", () => {
    const scheme = stubColorScheme(true);
    createService();

    setMode("light");
    expect(isDark()).toBe(false);

    scheme.setPrefersDark(true);
    TestBed.tick();
    expect(isDark()).toBe(false);
  });

  it("stops listening to the OS when destroyed", () => {
    const scheme = stubColorScheme(false);
    createService();

    TestBed.resetTestingModule();

    expect(scheme.query.removeEventListener).toHaveBeenCalledWith(
      "change",
      scheme.query.addEventListener.mock.calls[0][1]
    );
  });

  describe("Chart.js", () => {
    it("uses the dark text and arc border in dark, and restores its own defaults in light", () => {
      createService();

      setMode("dark");
      expect(Chart.defaults.color).toBe("#94a3b8");
      expect(Chart.defaults.elements.arc.borderColor).toBe("#1e293b");

      setMode("light");
      expect(Chart.defaults.color).toBe(LIGHT_TEXT);
      expect(Chart.defaults.elements.arc.borderColor).toBe(LIGHT_ARC_BORDER);
    });

    it("redraws the live charts when the theme changes", () => {
      // `_plugins` because the service's Chart.register invalidates every live chart's plugin cache.
      const chart = { update: vi.fn(), _plugins: { invalidate: vi.fn() } };
      const instances = Chart.instances as unknown as Record<string, unknown>;
      instances["theme-spec"] = chart;
      try {
        createService();
        expect(chart.update).not.toHaveBeenCalled();

        setMode("dark");

        expect(chart.update).toHaveBeenCalledWith("none");
      } finally {
        delete instances["theme-spec"];
      }
    });
  });

  describe("printing", () => {
    it("prints light and restores dark afterwards", () => {
      createService();
      setMode("dark");

      window.dispatchEvent(new Event("beforeprint"));
      expect(isDark()).toBe(false);
      expect(html.hasAttribute("data-bs-theme")).toBe(false);
      expect(Chart.defaults.color).toBe(LIGHT_TEXT);

      window.dispatchEvent(new Event("afterprint"));
      expect(isDark()).toBe(true);
      expect(html.getAttribute("data-bs-theme")).toBe("dark");
      expect(Chart.defaults.color).toBe("#94a3b8");
    });

    it("applies a choice made mid-print only once printing ends", () => {
      createService();

      window.dispatchEvent(new Event("beforeprint"));
      setMode("dark");
      expect(isDark()).toBe(false);

      window.dispatchEvent(new Event("afterprint"));
      expect(isDark()).toBe(true);
    });
  });
});
