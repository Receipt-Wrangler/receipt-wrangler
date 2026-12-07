import { expect, test, type Locator, type Page } from '@playwright/test';
import { stubTokenRefresh } from './helpers/auth';

// `--rw-bg`, the page canvas behind every route, in each theme.
const DARK_BG = 'rgb(11, 17, 32)';
const LIGHT_BG = 'rgb(248, 250, 252)';

// A field in error. Dark lifts the message and the label to #eea9a9, which is 5.37:1 even on a
// dialog, and keeps the underline at #e88c8c; light keeps Material's #d63333 for all three.
const FIELD_ERROR = {
  dark: { text: 'rgb(238, 169, 169)', underline: 'rgb(232, 140, 140)' },
  light: { text: 'rgb(214, 51, 51)', underline: 'rgb(214, 51, 51)' },
} as const;

// The Appearance choice is stored per browser (the persisted NGXS `layout` slice in localStorage),
// never on the server. Each test gets a fresh context, so each starts at the default, System, and
// nothing here touches shared state: these can run in parallel with everything else.
test.describe('Appearance (System / Light / Dark)', () => {
  test.use({ storageState: 'e2e/.auth/admin.json' });

  test.beforeEach(async ({ page }) => {
    await stubTokenRefresh(page);
  });

  async function openApp(page: Page) {
    // The avatar sits in the sidebar, which starts collapsed. The open flag is persisted, so seed
    // it (as login-qr.spec.ts does) rather than click the toggle, which would close an open one.
    // It merges into the stored slice on every load, so a picked theme survives the reloads below.
    await page.addInitScript(() => {
      const layout = JSON.parse(localStorage.getItem('layout') ?? '{}');
      localStorage.setItem('layout', JSON.stringify({ ...layout, isSidebarOpen: true }));
    });
    await page.goto('/');
    await expect(page).toHaveURL(/\/dashboard\/group\/\d+/);
    await expect(page.getByTestId('sidebar-content')).toBeVisible();
  }

  async function openAvatarMenu(page: Page) {
    await page.getByTestId('sidebar-avatar-menu').click();
    await expect(page.getByTestId('appearance-system')).toBeVisible();
  }

  // Focus and leave a required, empty field, then check every part of it that turns red.
  async function expectFieldError(scope: Locator, scheme: keyof typeof FIELD_ERROR) {
    const input = scope.getByLabel('Name', { exact: true });
    await input.focus();
    await input.blur();
    const field = scope.locator('mat-form-field', { hasText: 'Name is required.' });
    await expect(field.locator('mat-error')).toHaveCSS('color', FIELD_ERROR[scheme].text);
    await expect(field.locator('mat-label')).toHaveCSS('color', FIELD_ERROR[scheme].text);
    // The underline is the line ripple's ::before, which toHaveCSS cannot reach.
    await expect
      .poll(() =>
        field
          .locator('.mdc-line-ripple')
          .evaluate((el) => getComputedStyle(el, '::before').borderBottomColor),
      )
      .toBe(FIELD_ERROR[scheme].underline);
  }

  for (const scheme of ['dark', 'light'] as const) {
    test(`a field in error reads in ${scheme}, on a page and in a dialog`, async ({ page }) => {
      // No pick, so System follows the emulated OS.
      await page.emulateMedia({ colorScheme: scheme });

      await page.goto('/receipts/add');
      await expectFieldError(page.locator('app-receipt-form'), scheme);

      // Nothing is saved: the dialog is only opened and left.
      await page.goto('/categories');
      await page.getByTestId('category-add').click();
      await expectFieldError(page.getByRole('dialog'), scheme);
    });
  }

  test('picking Dark keeps the menu open, themes the app, and survives a reload', async ({ page }) => {
    await page.emulateMedia({ colorScheme: 'light' });
    await openApp(page);
    const html = page.locator('html');
    const content = page.getByTestId('sidebar-content');
    await expect(html).not.toHaveClass(/\brw-dark\b/);

    await openAvatarMenu(page);
    await expect(page.getByTestId('appearance-system')).toHaveAttribute('aria-checked', 'true');

    await page.getByTestId('appearance-dark').click();

    // Still open: the pick can be seen, and undone, without reopening the menu.
    await expect(page.getByRole('menu')).toBeVisible();
    await expect(page.getByTestId('appearance-dark')).toHaveAttribute('aria-checked', 'true');
    await expect(page.getByTestId('appearance-system')).toHaveAttribute('aria-checked', 'false');
    await expect(html).toHaveClass(/\brw-dark\b/);
    await expect(html).toHaveAttribute('data-bs-theme', 'dark');
    await expect(content).toHaveCSS('background-color', DARK_BG);

    await page.reload();
    await expect(html).toHaveClass(/\brw-dark\b/);
    await expect(content).toHaveCSS('background-color', DARK_BG);
    await openAvatarMenu(page);
    await expect(page.getByTestId('appearance-dark')).toHaveAttribute('aria-checked', 'true');
  });

  test('System follows the OS, and flips live when the OS does', async ({ page }) => {
    await page.emulateMedia({ colorScheme: 'dark' });
    await openApp(page);
    const html = page.locator('html');
    const content = page.getByTestId('sidebar-content');

    await expect(html).toHaveClass(/\brw-dark\b/);
    await expect(content).toHaveCSS('background-color', DARK_BG);

    await page.emulateMedia({ colorScheme: 'light' });

    await expect(html).not.toHaveClass(/\brw-dark\b/);
    await expect(html).not.toHaveAttribute('data-bs-theme');
    await expect(content).toHaveCSS('background-color', LIGHT_BG);
  });

  test('an explicit Light wins over a dark OS', async ({ page }) => {
    await page.emulateMedia({ colorScheme: 'dark' });
    await openApp(page);
    const html = page.locator('html');
    const content = page.getByTestId('sidebar-content');

    await openAvatarMenu(page);
    await page.getByTestId('appearance-light').click();

    await expect(page.getByTestId('appearance-light')).toHaveAttribute('aria-checked', 'true');
    await expect(html).not.toHaveClass(/\brw-dark\b/);
    await expect(html).not.toHaveAttribute('data-bs-theme');
    await expect(content).toHaveCSS('background-color', LIGHT_BG);

    await page.reload();
    await expect(html).not.toHaveClass(/\brw-dark\b/);
    await expect(content).toHaveCSS('background-color', LIGHT_BG);
  });
});
