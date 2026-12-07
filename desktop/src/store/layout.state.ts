import { Injectable } from '@angular/core';
import { Action, Selector, State, StateContext } from '@ngxs/store';
import {
  HideProgressBar,
  SetThemeMode,
  ShowProgressBar,
  ToggleIsSidebarOpen,
  ToggleShowProgressBar,
} from './layout.state.actions';

/**
 * The Appearance choice. `system` follows the OS (`prefers-color-scheme`). Stored per browser in the
 * persisted `layout` slice, so it survives logout and themes the login page too.
 */
export type ThemeMode = 'system' | 'light' | 'dark';

export const THEME_MODES: readonly ThemeMode[] = ['system', 'light', 'dark'];

export const DEFAULT_THEME_MODE: ThemeMode = 'system';

export function isThemeMode(value: unknown): value is ThemeMode {
  return (THEME_MODES as readonly unknown[]).includes(value);
}

export interface LayoutStateInterface {
  isSidebarOpen: boolean;
  showProgressBar: boolean;
  themeMode: ThemeMode;
}

@State<LayoutStateInterface>({
  name: 'layout',
  defaults: {
    isSidebarOpen: false,
    showProgressBar: false,
    themeMode: DEFAULT_THEME_MODE,
  },
})
@Injectable()
export class LayoutState {
  @Selector()
  static isSidebarOpen(state: LayoutStateInterface): boolean {
    return state.isSidebarOpen;
  }

  @Selector()
  static showProgressBar(state: LayoutStateInterface): boolean {
    return state.showProgressBar;
  }

  /**
   * The storage plugin restores the saved `layout` slice wholesale, so a browser that saved it before
   * this key existed loads without it. Anything that is not a known mode reads as the default.
   */
  @Selector()
  static themeMode(state: LayoutStateInterface): ThemeMode {
    return isThemeMode(state.themeMode) ? state.themeMode : DEFAULT_THEME_MODE;
  }

  @Action(ToggleIsSidebarOpen)
  setIsSidebarOpen({
    getState,
    patchState,
  }: StateContext<LayoutStateInterface>) {
    patchState({
      isSidebarOpen: !getState().isSidebarOpen,
    });
  }

  @Action(ToggleShowProgressBar)
  toggleShowProgressBar({
    getState,
    patchState,
  }: StateContext<LayoutStateInterface>) {
    patchState({
      showProgressBar: !getState().showProgressBar,
    });
  }

  @Action(HideProgressBar)
  hideProgressBar({ patchState }: StateContext<LayoutStateInterface>) {
    patchState({
      showProgressBar: false,
    });
  }

  @Action(ShowProgressBar)
  showProgressBar({ patchState }: StateContext<LayoutStateInterface>) {
    patchState({
      showProgressBar: true,
    });
  }

  @Action(SetThemeMode)
  setThemeMode(
    { patchState }: StateContext<LayoutStateInterface>,
    { themeMode }: SetThemeMode
  ) {
    patchState({ themeMode });
  }
}
