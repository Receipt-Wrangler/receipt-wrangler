import { expect, test, type Page } from '@playwright/test';
import { stubTokenRefresh } from './helpers/auth';

// `--rw-bg`, the page canvas behind every route, in each theme.
const DARK_BG = 'rgb(11, 17, 32)';
const LIGHT_BG = 'rgb(248, 250, 252)';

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
