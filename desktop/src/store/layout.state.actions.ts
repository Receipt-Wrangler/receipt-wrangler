import type { ThemeMode } from './layout.state';

export class ToggleIsSidebarOpen {
  static readonly type = '[Layout] Toggle isSidebarOpen';
  constructor() {}
}

export class ToggleShowProgressBar {
  static readonly type = '[Layout] Toggle showProgressBar';
  constructor() {}
}

export class HideProgressBar {
  static readonly type = '[Layout] Hide progressBar';
  constructor() {}
}

export class ShowProgressBar {
  static readonly type = '[Layout] Show progressBar';
  constructor() {}
}

export class SetThemeMode {
  static readonly type = '[Layout] Set themeMode';
  constructor(public themeMode: ThemeMode) {}
}
