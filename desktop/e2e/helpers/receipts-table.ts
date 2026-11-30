import { expect, type Locator, type Page } from '@playwright/test';

/**
 * Navigates to the receipts table for the user's own group and waits for the
 * toolbar. The overflow menu is the readiness probe because it is the one
 * toolbar control no permission or feature flag can hide.
 */
export async function gotoReceiptsTable(page: Page): Promise<string> {
  // storageState means we're already authed; "/" redirects to the dashboard
  // for the user's group, from which we can recover the group id.
  await page.goto('/');
  await page.waitForURL(/\/dashboard\/group\/\d+/);
  const groupId = page.url().match(/\/dashboard\/group\/(\d+)/)![1];
  await page.goto(`/receipts/group/${groupId}`);
  await expect(page.getByTestId('receipts-overflow-menu')).toBeVisible();

  return groupId;
}

/**
 * Opens the receipts table's overflow menu, which holds Quick Scan, Export,
 * Configure Columns, Poll email(s) and the selection actions.
 *
 * The menu closes on any click inside it, so callers that trigger more than one
 * item have to reopen it each time.
 */
export async function openReceiptsOverflowMenu(page: Page): Promise<void> {
  await page.getByTestId('receipts-overflow-menu').click();
  await expect(page.getByRole('menu')).toBeVisible();
}

/**
 * Opens a receipts-table row's ⋮ menu, which holds Duplicate and Delete.
 *
 * The menu renders in a CDK overlay outside the row, so assert on its entries
 * through the page (`page.getByTestId('receipt-delete')`), never through the row,
 * and assert an absent entry only with the menu open: an entry inside a closed
 * menu is never rendered, so a negative check against it passes regardless.
 */
export async function openReceiptRowMenu(row: Locator): Promise<void> {
  await row.getByTestId('receipt-row-menu').click();
  await expect(row.page().getByRole('menu')).toBeVisible();
}
