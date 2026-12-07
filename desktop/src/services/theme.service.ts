import { DOCUMENT } from "@angular/common";
import { computed, DestroyRef, effect, inject, Injectable, signal } from "@angular/core";
import { Store } from "@ngxs/store";
import { ArcElement, Chart } from "chart.js";
import { LayoutState } from "../store/layout.state";

export type ResolvedTheme = "light" | "dark";

/** The class on `<html>` every dark rule keys off (`src/theme/_tokens.scss`, `_mode.scss`). */
export const DARK_THEME_CLASS = "rw-dark";

const DARK_COLOR_SCHEME_QUERY = "(prefers-color-scheme: dark)";

/**
 * Chart.js draws on a canvas, so CSS cannot reach it. In dark mode, legend text is the muted text
 * token and the gaps between slices are the card surface they sit on. Light mode restores whatever
 * Chart.js had, i.e. its own defaults, untouched.
 */
const DARK_CHART_COLORS = { text: "#94a3b8", arcBorder: "#1e293b" } as const;

/**
 * Applies the Appearance choice (`LayoutState.themeMode`, set by dispatching `SetThemeMode`) to the
 * page: `rw-dark` plus `data-bs-theme="dark"` on `<html>` in dark, neither in light, and the
 * Chart.js colours to match.
 *
 * The inline script in `src/index.html` makes the same decision before Angular boots, so the first
 * paint is already in the right theme. The two must agree: change the resolution or the attributes
 * in both.
 */
@Injectable({ providedIn: "root" })
export class ThemeService {
  private readonly store = inject(Store);

  private readonly document = inject(DOCUMENT);

  private readonly themeMode = this.store.selectSignal(LayoutState.themeMode);

  /** Whether the OS asks for dark. Stays false where `matchMedia` does not exist (jsdom). */
  private readonly systemPrefersDark = signal(false);

  public readonly resolvedTheme = computed<ResolvedTheme>(() => {
    const mode = this.themeMode();
    if (mode === "system") {
      return this.systemPrefersDark() ? "dark" : "light";
    }
    return mode;
  });

  /** Printing is always light: paper is white. Set between `beforeprint` and `afterprint`. */
  private isPrinting = false;

  private readonly lightChartColors: { text: string; arcBorder: string };

  constructor() {
    // The directive registers every element on first render; doing it here first is a no-op for
    // it later, and means the arc defaults exist before they are read or overridden. Overriding
    // them before registration would be undone by it.
    Chart.register(ArcElement);
    this.lightChartColors = {
      text: String(Chart.defaults.color),
      arcBorder: String(Chart.defaults.elements.arc.borderColor),
    };

    const destroyRef = inject(DestroyRef);
    this.listenForSystemPreference(destroyRef);
    this.listenForPrint(destroyRef);

    effect(() => {
      const theme = this.resolvedTheme();
      if (!this.isPrinting) {
        this.apply(theme);
      }
    });
  }

  private listenForSystemPreference(destroyRef: DestroyRef): void {
    const query = this.document.defaultView?.matchMedia?.(DARK_COLOR_SCHEME_QUERY);
    if (!query) {
      return;
    }

    this.systemPrefersDark.set(query.matches);
    const onChange = (event: MediaQueryListEvent) => this.systemPrefersDark.set(event.matches);
    query.addEventListener("change", onChange);
    destroyRef.onDestroy(() => query.removeEventListener("change", onChange));
  }

  // Synchronous on purpose: the browser lays out the printout right after `beforeprint` returns,
  // before an effect could run.
  private listenForPrint(destroyRef: DestroyRef): void {
    const view = this.document.defaultView;
    if (!view) {
      return;
    }

    const beforePrint = () => {
      this.isPrinting = true;
      this.apply("light");
    };
    const afterPrint = () => {
      this.isPrinting = false;
      this.apply(this.resolvedTheme());
    };
    view.addEventListener("beforeprint", beforePrint);
    view.addEventListener("afterprint", afterPrint);
    destroyRef.onDestroy(() => {
      view.removeEventListener("beforeprint", beforePrint);
      view.removeEventListener("afterprint", afterPrint);
    });
  }

  private apply(theme: ResolvedTheme): void {
    const root = this.document.documentElement;
    const dark = theme === "dark";
    root.classList.toggle(DARK_THEME_CLASS, dark);
    if (dark) {
      root.setAttribute("data-bs-theme", "dark");
    } else {
      root.removeAttribute("data-bs-theme");
    }

    this.applyChartColors(dark ? DARK_CHART_COLORS : this.lightChartColors);
  }

  private applyChartColors(colors: { text: string; arcBorder: string }): void {
    if (
      Chart.defaults.color === colors.text &&
      Chart.defaults.elements.arc.borderColor === colors.arcBorder
    ) {
      return;
    }

    Chart.defaults.color = colors.text;
    Chart.defaults.elements.arc.borderColor = colors.arcBorder;
    // A chart resolves its options from the defaults when it updates, so redraw the live ones.
    Object.values(Chart.instances).forEach((chart) => chart.update("none"));
  }
}
