import { expect, type Route, test } from '@playwright/test';
import { creds, stubTokenRefresh } from './helpers/auth';
import {
  apiCreateGroup,
  apiDeleteGroupById,
  apiGetUserId,
  uniqueName,
  withAdminApi,
} from './helpers/provisioning';
import {
  injectQuickScanAppData,
  openQuickScanDialog,
  parseMultipartFields,
  selectImageGroup,
  tallReceiptPng,
  uploadQuickScanImages,
} from './helpers/quick-scan';

// Deeper Quick Scan DIALOG behavior, complementing quick-scan-dialog.spec.ts
// (which asserts a single static config snapshot). Everything is driven by
// client-side AppData injection (see helpers/quick-scan.ts) so no server config
// is mutated. The two SUBMIT specs mock POST /receipt/quickScan: the backend
// validates each group's PERSISTED config (which we intentionally don't touch),
// so a real submit would 400 — capturing the request instead lets us assert the
// exact multipart the client builds (the "falls off the submission" half the
// mobile suite can't observe, since its queued receipt has no id).

test.use({ storageState: 'e2e/.auth/admin.json' });

test.describe('Quick scan dialog behavior', () => {
  let groupA: { id: number; name: string };
  let groupB: { id: number; name: string };
  let adminId: number;

  test.beforeAll(async () => {
    await withAdminApi(async (api) => {
      groupA = await apiCreateGroup(api, uniqueName('qs-a'));
      groupB = await apiCreateGroup(api, uniqueName('qs-b'));
      adminId = await apiGetUserId(api, creds('admin').username);
    });
  });

  test.afterAll(async () => {
    await withAdminApi(async (api) => {
      await apiDeleteGroupById(api, String(groupA.id));
      await apiDeleteGroupById(api, String(groupB.id));
    });
  });

  test.beforeEach(async ({ page }) => {
    await stubTokenRefresh(page);
  });

  // Gap #1 — a user-preference paid-by preset "falls off the FORM" when the
  // selected group hides paid-by, while a preset for a shown field is honored.
  test('a preset paid-by falls off the form when the group hides it; a preset status is kept', async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false, // hidden -> preset must fall off
            quickScanDefaultPaidByType: 'UPLOADER',
            quickScanStatusEnabled: true, // shown -> preset honored
            quickScanStatusRequired: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
      ],
      // The caller has a preset group (A), paid-by (admin) and status (OPEN).
      userPreferences: {
        quickScanDefaultGroupId: groupA.id,
        quickScanDefaultPaidById: adminId,
        quickScanDefaultStatus: 'OPEN',
      },
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    // Group A is preselected from the prefill, so its config drives the fields.
    await expect(dialog.getByRole('combobox', { name: 'Group' })).toBeVisible();

    // Paid-by is hidden by group A -> the preset admin fell off (field absent).
    await expect(dialog.getByRole('combobox', { name: 'Paid By' })).toHaveCount(0);

    // Status is shown -> the preset OPEN is prefilled (trigger reads "Open").
    const status = dialog.getByRole('combobox', { name: 'Status' });
    await expect(status).toBeVisible();
    await expect(status).toContainText('Open');
  });

  // Gap #4 — the same preset paid-by "falls off the SUBMISSION": it is sent as
  // the empty sentinel (not the stale admin id), while the shown status is sent.
  test('a preset paid-by falls off the submission (sent as the empty sentinel)', async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false,
            quickScanDefaultPaidByType: 'UPLOADER',
            quickScanStatusEnabled: true,
            quickScanStatusRequired: true,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
      ],
      userPreferences: {
        quickScanDefaultGroupId: groupA.id,
        quickScanDefaultPaidById: adminId,
        quickScanDefaultStatus: 'OPEN',
      },
    });

    const requests: { body: Buffer | null; contentType: string }[] = [];
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      const req = route.request();
      requests.push({
        body: req.postDataBuffer(),
        contentType: req.headers()['content-type'] ?? '',
      });
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await expect(dialog.getByRole('combobox', { name: 'Paid By' })).toHaveCount(0);

    await dialog.getByTestId('dialog-submit-button').click();
    await expect(page.getByText('Successfully queued', { exact: false })).toBeVisible();
    await expect(dialog).toBeHidden();

    expect(requests).toHaveLength(1);
    expect(requests[0].body).not.toBeNull();
    const fields = parseMultipartFields(requests[0].body!, requests[0].contentType);
    expect(fields.get('groupIds')).toEqual([String(groupA.id)]);
    expect(fields.get('paidByUserIds')).toEqual(['']); // preset admin discarded
    expect(fields.get('statuses')).toEqual(['OPEN']); // preset status kept
  });

  // Gap #3 — changing an image's group re-runs configureImages and flips which
  // fields are shown/required for that image.
  test("switching an image's group re-flips which fields are shown", async ({ page }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false, // A: paid-by hidden, status shown
            quickScanStatusEnabled: true,
            quickScanStatusRequired: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
        {
          groupId: groupB.id,
          config: {
            quickScanPaidByEnabled: true, // B: paid-by shown, status hidden
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
      ],
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);

    // Group A: paid-by hidden, status shown.
    await selectImageGroup(page, dialog, groupA.name);
    await expect(dialog.getByRole('combobox', { name: 'Status' })).toBeVisible();
    await expect(dialog.getByRole('combobox', { name: 'Paid By' })).toHaveCount(0);

    // Switch to group B: the field set flips — paid-by shown, status hidden.
    await selectImageGroup(page, dialog, groupB.name);
    await expect(dialog.getByRole('combobox', { name: 'Paid By' })).toBeVisible();
    await expect(dialog.getByRole('combobox', { name: 'Status' })).toHaveCount(0);
  });

  // Gap #5 — the positive category path: a required category picked from the
  // per-group catalog lets the submit through and rides the multipart.
  test('a required category selected via the picker lets the submit through', async ({
    page,
  }) => {
    const category = { id: 987654, name: 'E2E QS Category' };
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: true, // shown + required
            quickScanCategoriesRequired: true,
            quickScanTagsEnabled: false,
          },
        },
      ],
      groupCategories: { [groupA.id]: [category] },
    });

    const requests: { body: Buffer | null; contentType: string }[] = [];
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      const req = route.request();
      requests.push({
        body: req.postDataBuffer(),
        contentType: req.headers()['content-type'] ?? '',
      });
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await selectImageGroup(page, dialog, groupA.name);

    const categories = dialog.getByRole('combobox', { name: 'Categories' });
    await expect(categories).toBeVisible();
    await categories.click();
    await categories.fill(category.name);
    await page.getByRole('option', { name: category.name, exact: true }).click();

    await dialog.getByTestId('dialog-submit-button').click();
    await expect(page.getByText('Successfully queued', { exact: false })).toBeVisible();
    await expect(dialog).toBeHidden();

    expect(requests).toHaveLength(1);
    expect(requests[0].body).not.toBeNull();
    const fields = parseMultipartFields(requests[0].body!, requests[0].contentType);
    expect(fields.get('groupIds')).toEqual([String(groupA.id)]);
    expect(fields.get('categoryIds')).toEqual([String(category.id)]);
  });

  // Gap #6 — two images on two groups get independent field sets, and one
  // image's unmet required field blocks the WHOLE submit (nothing is sent).
  test("two images on different groups get independent fields; one missing required field blocks submit", async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false, // image 0 (A): status required
            quickScanStatusEnabled: true,
            quickScanStatusRequired: true,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
        {
          groupId: groupB.id,
          config: {
            quickScanPaidByEnabled: true, // image 1 (B): paid-by required
            quickScanPaidByRequired: true,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
      ],
    });

    // The form must block this client-side — fail loudly if a POST escapes.
    let posted = false;
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      posted = true;
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 2);

    // Image 0 -> group A: status shown+required, paid-by hidden. Fill its status
    // so only image 1 is left missing a required field.
    const slide0 = dialog.getByTestId('quick-scan-slide').nth(0);
    await selectImageGroup(page, slide0, groupA.name);
    await expect(slide0.getByRole('combobox', { name: 'Status' })).toBeVisible();
    await expect(slide0.getByRole('combobox', { name: 'Paid By' })).toHaveCount(0);
    await slide0.getByRole('combobox', { name: 'Status' }).click();
    await page.getByRole('option', { name: 'Open', exact: true }).click();

    // Image 1 -> group B: paid-by shown+required, status hidden. Leave paid-by empty.
    await dialog.getByTestId('quick-scan-nav-right').getByRole('button').click();
    const slide1 = dialog.getByTestId('quick-scan-slide').nth(1);
    await expect(slide1.getByRole('combobox', { name: 'Group' })).toBeVisible();
    await selectImageGroup(page, slide1, groupB.name);
    await expect(slide1.getByRole('combobox', { name: 'Paid By' })).toBeVisible();
    await expect(slide1.getByRole('combobox', { name: 'Status' })).toHaveCount(0);

    // Submit is blocked: image 1's required paid-by is empty -> error, no POST.
    await dialog.getByTestId('dialog-submit-button').click();
    await expect(
      page.getByText('Please fill in all required fields', { exact: false }),
    ).toBeVisible();
    await expect(dialog).toBeVisible(); // dialog stays open
    expect(posted).toBe(false);
  });

  // A blocked submit says WHERE: the dialog moves to the first image missing a field, every missing
  // field turns red with its message, and the first is scrolled into view.
  test('a blocked submit moves to the image missing fields, marks them and scrolls to the first', async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false, // image 0 (A): only the group is required
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
          },
        },
        {
          groupId: groupB.id,
          config: {
            quickScanPaidByEnabled: true, // image 1 (B): paid-by and categories required
            quickScanPaidByRequired: true,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: true,
            quickScanCategoriesRequired: true,
            quickScanTagsEnabled: false,
          },
        },
      ],
    });

    let posted = false;
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      posted = true;
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    // A short image, then a tall photo. Submit sits right under the image being shown, so once
    // the dialog moves to the tall one its fields are far below where the user clicked.
    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await uploadQuickScanImages(dialog, 1, tallReceiptPng());

    const slide0 = dialog.getByTestId('quick-scan-slide').nth(0);
    const slide1 = dialog.getByTestId('quick-scan-slide').nth(1);
    await selectImageGroup(page, slide0, groupA.name);
    await dialog.getByTestId('quick-scan-nav-right').getByRole('button').click();
    await selectImageGroup(page, slide1, groupB.name);
    const paidBy = slide1.getByRole('combobox', { name: 'Paid By' });
    await expect(paidBy).toBeVisible();

    // Back to the complete image, then submit from there.
    await dialog.getByTestId('quick-scan-nav-left').getByRole('button').click();
    await expect(slide0).toHaveAttribute('aria-hidden', 'false');
    await expect(paidBy).not.toBeInViewport();

    await dialog.getByTestId('dialog-submit-button').click();

    await expect(page.getByText('Please fill in all required fields on image 2.')).toBeVisible();
    await expect(slide1).toHaveAttribute('aria-hidden', 'false');
    await expect(slide1.getByText('Paid By is required.')).toBeVisible();
    await expect(slide1.getByText('Categories is required.')).toBeVisible();
    await expect(paidBy).toBeInViewport();
    expect(posted).toBe(false);

    // Filling a field clears its error; the other stays.
    await paidBy.click();
    await page.getByRole('option').first().click();
    await expect(slide1.getByText('Paid By is required.')).toHaveCount(0);
    await expect(slide1.getByText('Categories is required.')).toBeVisible();
  });
  // The comment field: shown per config AND the caller's group.comments.create,
  // required blocks the submit, and the typed text rides the multipart.
  test('a required comment blocks submit until filled, then rides the multipart', async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
            quickScanCommentEnabled: true,
            quickScanCommentRequired: true,
          },
        },
      ],
      groupPermissions: { [groupA.id]: ['group.receipts.quick-scan', 'group.comments.create'] },
    });

    const requests: { body: Buffer | null; contentType: string }[] = [];
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      const req = route.request();
      requests.push({
        body: req.postDataBuffer(),
        contentType: req.headers()['content-type'] ?? '',
      });
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await selectImageGroup(page, dialog, groupA.name);

    const comment = dialog.getByTestId('quick-scan-comment').getByRole('textbox');
    await expect(comment).toBeVisible();

    // Empty + required → the submit is refused and nothing is sent.
    await dialog.getByTestId('dialog-submit-button').click();
    await expect(page.getByText('Please fill in all required fields', { exact: false })).toBeVisible();
    expect(requests).toHaveLength(0);

    await comment.fill('Client dinner, reimbursable');
    await dialog.getByTestId('dialog-submit-button').click();
    await expect(page.getByText('Successfully queued', { exact: false })).toBeVisible();

    expect(requests).toHaveLength(1);
    const fields = parseMultipartFields(requests[0].body!, requests[0].contentType);
    expect(fields.get('comments')).toEqual(['Client dinner, reimbursable']);
  });

  // Without group.comments.create the field is hidden even when the group enables
  // AND requires it — otherwise a member who cannot comment could never quick scan.
  test('the comment field is hidden without group.comments.create and does not block submit', async ({
    page,
  }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
            quickScanCommentEnabled: true,
            quickScanCommentRequired: true,
          },
        },
      ],
      groupPermissions: { [groupA.id]: ['group.receipts.quick-scan'] },
    });

    const requests: { body: Buffer | null; contentType: string }[] = [];
    await page.route('**/api/receipt/quickScan', async (route: Route) => {
      const req = route.request();
      requests.push({
        body: req.postDataBuffer(),
        contentType: req.headers()['content-type'] ?? '',
      });
      await route.fulfill({ status: 200, contentType: 'application/json', body: '{}' });
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await selectImageGroup(page, dialog, groupA.name);

    await expect(dialog.getByTestId('quick-scan-comment')).toHaveCount(0);

    await dialog.getByTestId('dialog-submit-button').click();
    await expect(page.getByText('Successfully queued', { exact: false })).toBeVisible();
    expect(requests).toHaveLength(1);
    const fields = parseMultipartFields(requests[0].body!, requests[0].contentType);
    expect(fields.get('comments')).toEqual(['']);
  });

  // hideComments hides the whole group's comments, so it hides the quick-scan
  // comment field too, without the config being changed.
  test('the comment field is hidden when the group hides comments', async ({ page }) => {
    await injectQuickScanAppData(page, {
      groupConfigs: [
        {
          groupId: groupA.id,
          config: {
            quickScanPaidByEnabled: false,
            quickScanStatusEnabled: false,
            quickScanDefaultStatus: 'OPEN',
            quickScanCategoriesEnabled: false,
            quickScanTagsEnabled: false,
            quickScanCommentEnabled: true,
            quickScanCommentRequired: true,
            hideComments: true,
          },
        },
      ],
      groupPermissions: { [groupA.id]: ['group.receipts.quick-scan', 'group.comments.create'] },
    });

    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 1);
    await selectImageGroup(page, dialog, groupA.name);

    await expect(dialog.getByTestId('quick-scan-comment')).toHaveCount(0);
  });

  // The carousel under the images used to act on keys from anything inside it:
  // a space typed into an image's field was swallowed and switched images.
  test('typing a space into an image field keeps the space and the image', async ({ page }) => {
    await injectQuickScanAppData(page);
    const dialog = await openQuickScanDialog(page, groupA.id);
    await uploadQuickScanImages(dialog, 2);

    const slides = dialog.getByTestId('quick-scan-slide');
    const clear = slides.nth(0).getByTestId('quick-scan-group').getByTestId('autocomplete-clear');
    if (await clear.count()) {
      await clear.first().click();
    }
    const groupField = slides.nth(0).getByRole('combobox', { name: 'Group' });
    await groupField.click();
    await page.keyboard.type('a b');

    await expect(groupField).toHaveValue('a b');
    await expect(slides.nth(1)).toBeHidden();
    await expect(slides.nth(0)).toBeVisible();
  });
});
