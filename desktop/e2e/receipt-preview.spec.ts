import { expect, test, type Locator, type Page } from '@playwright/test';
import { creds, stubTokenRefresh } from './helpers/auth';
import {
  apiCreateComment,
  apiCreateGroup,
  apiCreateReceipt,
  apiDeleteGroupById,
  apiGetGroupMembers,
  apiGetRoleId,
  apiGetUserId,
  apiSetGroupRoster,
  apiUploadReceiptImage,
  uniqueName,
  withAdminApi,
} from './helpers/provisioning';
import { RECEIPT_PNG } from './helpers/quick-scan';
import { openReceiptRowMenu } from './helpers/receipts-table';

// The receipt preview panel, end to end.
//
// The unit specs hand the panel a receipt built by hand; this proves it renders
// what the real GET /receipt/{id} returns — items split through linkedItems,
// shares grouped per member, comments and an image fetched through the real
// image endpoint, which opens in the fullscreen viewer — and that the receipts
// table drives it: Preview toggles it, the arrows step through the rows on the
// page and stop at its ends, Esc closes it, and deleting the previewed receipt
// from the row menu closes it too.
//
// It runs in its own group so the page holds exactly its three receipts. The
// admin created the group, so holds Legacy Owner there; e2e-user joins as a
// Legacy Viewer, who can read the receipts (and so preview them) but neither
// edit them nor reach the row menu.

test.use({ storageState: 'e2e/.auth/admin.json' });

test.describe('Receipt preview', () => {
  test.describe.configure({ mode: 'serial' });

  const groupName = uniqueName('preview-group');
  const heavyName = uniqueName('preview-heavy');
  const plainNames = [uniqueName('preview-plain-a'), uniqueName('preview-plain-b')];
  let groupId: number;
  let heavyId: number;
  let adminId: number;

  test.beforeAll(async () => {
    await withAdminApi(async (api) => {
      adminId = await apiGetUserId(api, creds('admin').username);
      const userId = await apiGetUserId(api, creds('user').username);
      groupId = (await apiCreateGroup(api, groupName)).id;

      // e2e-user joins first, so items can be charged to them.
      const members = await apiGetGroupMembers(api, groupId);
      const adminGroupRoleId = members.find((m) => m.userId === adminId)!.groupRoleId;
      const viewerRoleId = await apiGetRoleId(api, 'Legacy Viewer', 'GROUP');
      const roster = await apiSetGroupRoster(api, groupId, {
        name: groupName,
        members: [
          { userId: adminId, groupRoleId: adminGroupRoleId },
          { userId, groupRoleId: viewerRoleId },
        ],
      });
      expect(roster.status()).toBe(200);

      heavyId = await apiCreateReceipt(api, {
        groupId,
        paidByUserId: adminId,
        name: heavyName,
        amount: '60.00',
        date: '2024-01-03T00:00:00Z',
        receiptItems: [
          {
            name: 'Ground coffee',
            amount: '30.00',
            status: 'OPEN',
            linkedItems: [
              { name: 'Ground coffee', amount: '15.00', status: 'OPEN', chargedToUserId: adminId },
              { name: 'Ground coffee', amount: '15.00', status: 'OPEN', chargedToUserId: userId },
            ],
          },
          { name: 'Salmon', amount: '20.00', status: 'OPEN', chargedToUserId: userId },
          { name: 'Paper towels', amount: '10.00', status: 'OPEN' },
        ],
      });
      for (const n of [1, 2, 3, 4]) {
        await apiCreateComment(api, { receiptId: heavyId, comment: `Preview comment ${n}` });
      }
      await apiUploadReceiptImage(api, { receiptId: heavyId, filePath: RECEIPT_PNG });

      for (const [index, name] of plainNames.entries()) {
        await apiCreateReceipt(api, {
          groupId,
          paidByUserId: adminId,
          name,
          date: `2024-01-0${2 - index}T00:00:00Z`,
        });
      }
    });
  });

  test.afterAll(async () => {
    await withAdminApi(async (api) => {
      try {
        // Cascades the receipts and frees e2e-user's group role.
        await apiDeleteGroupById(api, String(groupId));
      } catch {
        // Best effort; a leaked group does not affect other specs.
      }
    });
  });

  const gotoGroup = async (page: Page): Promise<void> => {
    await stubTokenRefresh(page);
    await page.goto(`/receipts/group/${groupId}`);
    await expect(rowFor(page, heavyName)).toBeVisible();
  };

  const rowFor = (page: Page, name: string): Locator =>
    page.getByRole('row').filter({ hasText: name }).first();

  const panelOf = (page: Page): Locator => page.getByTestId('receipt-preview-panel');

  /** The three receipt names in the order the table shows them. */
  const namesInTableOrder = async (page: Page): Promise<string[]> => {
    const rows = await page.getByRole('row').filter({ has: page.getByTestId('receipt-preview') }).allTextContents();
    const all = [heavyName, ...plainNames];
    return rows.map((text) => all.find((name) => text.includes(name))!);
  };

  test('previews a receipt beside the list, with its shares, items, comments and image', async ({ page }) => {
    await gotoGroup(page);
    const row = rowFor(page, heavyName);

    await row.getByTestId('receipt-preview').click();
    const panel = panelOf(page);
    await expect(panel).toBeVisible();
    await expect(panel.getByTestId('receipt-preview-name')).toHaveText(heavyName);
    // Separator-tolerant: the currency display is a global System Setting.
    await expect(panel.getByTestId('receipt-preview-amount')).toHaveText(/60[.,]00/);

    // The previewed row is tinted, and the list is pushed aside, not covered.
    await expect(row).toHaveClass(/rw-table-row--highlighted/);
    const tableBox = (await page.getByTestId('receipts-table').boundingBox())!;
    const panelBox = (await panel.boundingBox())!;
    expect(tableBox.x + tableBox.width).toBeLessThanOrEqual(panelBox.x + 1);
    // The narrower table scrolls sideways with the Actions column pinned, so the
    // row's actions are wholly on screen rather than clipped by the table's card.
    for (const action of ['receipt-edit', 'receipt-preview', 'receipt-row-menu']) {
      await expect(row.getByTestId(action)).toBeInViewport({ ratio: 1 });
    }

    // Two members share the receipt; the payer's own part is never owed.
    await expect(panel.getByTestId('receipt-preview-share')).toHaveCount(2);
    await expect(panel.getByTestId('receipt-preview-share-summary')).toContainText('still owed');
    // Each member's items' own status; nothing is resolved yet.
    await expect(panel.getByTestId('receipt-preview-share-state')).toHaveText(['Open', 'Open']);

    await expect(panel.getByTestId('receipt-preview-item')).toHaveText([
      /Ground coffee\s+Split 2 ways/,
      /Salmon\s+Charged to E2E User/,
      /Paper towels\s+Not charged to anyone/,
    ]);

    // The latest three of four comments, the earliest behind a toggle.
    await expect(panel.getByTestId('receipt-preview-comment')).toHaveCount(3);
    await expect(panel.getByTestId('receipt-preview-comments-toggle')).toHaveText('Show 1 earlier comment');
    await panel.getByTestId('receipt-preview-comments-toggle').click();
    await expect(panel.getByTestId('receipt-preview-comment')).toHaveCount(4);

    // The image arrives through the real endpoint once the receipt has stayed in view.
    await expect(panel.getByTestId('receipt-preview-image').locator('img')).toBeVisible();
  });

  test("expands a member to the items behind their share", async ({ page }) => {
    await gotoGroup(page);
    await rowFor(page, heavyName).getByTestId('receipt-preview').click();
    const panel = panelOf(page);

    const user = panel.getByTestId('receipt-preview-share').filter({ hasText: 'E2E User' });
    await expect(user).toHaveAttribute('aria-expanded', 'false');
    await user.click();

    await expect(user).toHaveAttribute('aria-expanded', 'true');
    const items = panel.getByTestId('receipt-preview-share-items');
    await expect(items).toContainText('Salmon');
    await expect(items).toContainText(/Ground coffee\s+1\/2 of/);
  });

  test('steps through the rows on the page and stops at either end', async ({ page }) => {
    await gotoGroup(page);
    const order = await namesInTableOrder(page);
    expect(order).toHaveLength(3);

    await rowFor(page, order[0]).getByTestId('receipt-preview').click();
    const panel = panelOf(page);
    const previous = panel.getByTestId('receipt-preview-previous').locator('button');
    const next = panel.getByTestId('receipt-preview-next').locator('button');

    await expect(panel.getByTestId('receipt-preview-position')).toHaveText('· 1 of 3');
    await expect(previous).toBeDisabled();

    await next.click();
    await expect(panel.getByTestId('receipt-preview-name')).toHaveText(order[1]);
    await expect(rowFor(page, order[1])).toHaveClass(/rw-table-row--highlighted/);

    await next.click();
    await expect(panel.getByTestId('receipt-preview-name')).toHaveText(order[2]);
    await expect(panel.getByTestId('receipt-preview-position')).toHaveText('· 3 of 3');
    await expect(next).toBeDisabled();

    await previous.click();
    await expect(panel.getByTestId('receipt-preview-name')).toHaveText(order[1]);
  });

  test('closes on Esc and on its own toggle, handing focus back to the row', async ({ page }) => {
    await gotoGroup(page);
    const toggle = rowFor(page, heavyName).getByTestId('receipt-preview').locator('button');

    await toggle.click();
    await expect(panelOf(page)).toBeVisible();
    await expect(toggle).toHaveAttribute('aria-expanded', 'true');

    await page.keyboard.press('Escape');
    await expect(panelOf(page)).toHaveCount(0);
    await expect(toggle).toBeFocused();
    await expect(toggle).toHaveAttribute('aria-expanded', 'false');

    await toggle.click();
    await expect(panelOf(page)).toBeVisible();
    await toggle.click();
    await expect(panelOf(page)).toHaveCount(0);
  });

  test('opens an image in the fullscreen viewer, over the panel', async ({ page }) => {
    await gotoGroup(page);
    await rowFor(page, heavyName).getByTestId('receipt-preview').click();
    const panel = panelOf(page);
    const tile = panel.getByTestId('receipt-preview-image');
    await expect(tile.locator('img')).toBeVisible();

    await tile.click();
    const dialog = page.getByRole('dialog');
    await expect(dialog.getByRole('heading', { level: 2 })).toHaveText(heavyName);
    await expect(dialog.getByTestId('receipt-image-slide')).toHaveCount(1);
    await expect(dialog.getByTestId('receipt-image-slide')).toBeVisible();

    // Esc is the dialog's: the panel stays open, and focus returns to the tile.
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveCount(0);
    await expect(panel).toBeVisible();
    await expect(tile).toBeFocused();

    await tile.click();
    await dialog.getByTestId('receipt-image-dialog-close').locator('button').click();
    await expect(dialog).toHaveCount(0);
    await expect(panel).toBeVisible();
  });

  test('opens the full receipt from the panel', async ({ page }) => {
    await gotoGroup(page);
    await rowFor(page, heavyName).getByTestId('receipt-preview').click();

    await panelOf(page).getByTestId('receipt-preview-open').click();

    await expect(page).toHaveURL(new RegExp(`/receipts/${heavyId}/view`));
    await expect(panelOf(page)).toHaveCount(0);
  });

  test('keeps Duplicate and Delete in the row menu, and closes the preview of a deleted receipt', async ({ page }) => {
    // Its own receipt, so the shared three stay as the other tests count them.
    const target = uniqueName('preview-delete');
    await withAdminApi((api) =>
      apiCreateReceipt(api, { groupId, paidByUserId: adminId, name: target, date: '2024-01-04T00:00:00Z' })
    );
    await gotoGroup(page);
    const row = rowFor(page, target);
    await row.getByTestId('receipt-preview').click();
    await expect(panelOf(page).getByTestId('receipt-preview-name')).toHaveText(target);

    await openReceiptRowMenu(row);
    await expect(page.getByTestId('receipt-duplicate')).toBeVisible();
    await page.getByTestId('receipt-delete').click();
    const dialog = page.getByRole('dialog');
    await expect(dialog).toBeVisible();
    await dialog.getByTestId('dialog-submit-button').click();

    await expect(rowFor(page, target)).toHaveCount(0);
    await expect(panelOf(page)).toHaveCount(0);
  });

  test.describe('as a Legacy Viewer', () => {
    test.use({ storageState: 'e2e/.auth/user.json' });

    test('previews the receipt but is offered no edit and no row menu', async ({ page }) => {
      await gotoGroup(page);
      const row = rowFor(page, heavyName);

      await expect(row.getByTestId('receipt-edit')).toHaveCount(0);
      await expect(row.getByTestId('receipt-row-menu')).toHaveCount(0);

      await row.getByTestId('receipt-preview').click();
      const panel = panelOf(page);
      await expect(panel.getByTestId('receipt-preview-name')).toHaveText(heavyName);
      await expect(panel.getByTestId('receipt-preview-open')).toBeVisible();
      await expect(panel.getByTestId('receipt-preview-edit')).toHaveCount(0);
    });
  });
});
