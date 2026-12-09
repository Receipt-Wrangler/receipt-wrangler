import { expect, test, type Page, type Request } from '@playwright/test';
import { creds, stubTokenRefresh } from './helpers/auth';
import {
  apiCreateCustomField,
  apiCreateGroup,
  apiCreateReceipt,
  apiCreateRole,
  apiDeleteCustomFieldById,
  apiDeleteGroupById,
  apiDeleteRoleByName,
  apiDeleteUserByName,
  apiGetCustomFieldById,
  apiGetUserId,
  uniqueName,
  withAdminApi,
} from './helpers/provisioning';

// Filtering the receipts table by custom field values, end to end.
//
// The unit specs cover the normalizer, the row forms and the chips against a
// mocked store, so what only an e2e can prove is the wire:
//
//   - each type's condition goes out in the shape the server accepts (option
//     ids, a real boolean, numbers, a bare yyyy-MM-dd day, no value at all for
//     WITHIN_CURRENT_MONTH) and the table really narrows;
//   - the conditions survive a reload. They are persisted to localStorage, and
//     a DATE day must come back as the SAME day in the datepicker west of UTC,
//     which is why this file runs in Los Angeles;
//   - a user without app.custom-fields.read, sharing the browser, has another
//     account's conditions dropped from the request rather than 403-ing the page,
//     and does not wipe them by applying a filter of their own.
//
// Runs as admin (Legacy Admin holds app.custom-fields.*) and seeds its own group
// and fields, so the table holds exactly these receipts.

test.use({ storageState: 'e2e/.auth/admin.json', timezoneId: 'America/Los_Angeles' });

test.describe('Receipts table — custom field filters', () => {
  test.describe.configure({ mode: 'serial' });

  const prefix = uniqueName('cff');
  const names = {
    text: `${prefix} Project Code`,
    select: `${prefix} Department`,
    currency: `${prefix} Mileage`,
    date: `${prefix} Trip Date`,
    boolean: `${prefix} Reimbursed`,
  };
  const receipts = {
    sales: `${prefix}-sales`,
    engineering: `${prefix}-engineering`,
    blank: `${prefix}-blank`,
    thisMonth: `${prefix}-this-month`,
  };

  let groupId: number;
  const ids = { text: 0, select: 0, currency: 0, date: 0, boolean: 0 };
  let salesOptionId: number;

  // Today's UTC day: the backend runs in the default UTC app zone, which is
  // the zone WITHIN_CURRENT_MONTH is resolved in.
  const todayUtc = new Date().toISOString().slice(0, 10);

  test.beforeAll(async () => {
    await withAdminApi(async (api) => {
      const adminId = await apiGetUserId(api, creds('admin').username);
      groupId = (await apiCreateGroup(api, uniqueName('cff-grp'))).id;

      ids.text = (await apiCreateCustomField(api, { name: names.text, type: 'TEXT' })).id;
      ids.select = (
        await apiCreateCustomField(api, { name: names.select, type: 'SELECT', options: ['Engineering', 'Sales'] })
      ).id;
      ids.currency = (await apiCreateCustomField(api, { name: names.currency, type: 'CURRENCY' })).id;
      ids.date = (await apiCreateCustomField(api, { name: names.date, type: 'DATE' })).id;
      ids.boolean = (await apiCreateCustomField(api, { name: names.boolean, type: 'BOOLEAN' })).id;

      const options = (await apiGetCustomFieldById(api, ids.select)).options ?? [];
      const optionId = (value: string) => options.find((option) => option.value === value)!.id;
      salesOptionId = optionId('Sales');

      const create = (name: string, customFields: Parameters<typeof apiCreateReceipt>[1]['customFields']) =>
        apiCreateReceipt(api, { groupId, paidByUserId: adminId, name, customFields });

      // Years in the past, so neither can ever fall in the current month.
      await create(receipts.sales, [
        { customFieldId: ids.text, stringValue: 'PRJ-2041' },
        { customFieldId: ids.select, selectValue: salesOptionId },
        { customFieldId: ids.currency, currencyValue: '42.50' },
        { customFieldId: ids.date, dateValue: '2024-03-15T00:00:00Z' },
        { customFieldId: ids.boolean, booleanValue: true },
      ]);
      await create(receipts.engineering, [
        { customFieldId: ids.text, stringValue: 'PRJ-1000' },
        { customFieldId: ids.select, selectValue: optionId('Engineering') },
        { customFieldId: ids.currency, currencyValue: '150.00' },
        { customFieldId: ids.date, dateValue: '2024-04-02T00:00:00Z' },
        { customFieldId: ids.boolean, booleanValue: false },
      ]);
      // No custom values at all: it must never match a condition, even "No".
      await create(receipts.blank, undefined);
      await create(receipts.thisMonth, [{ customFieldId: ids.date, dateValue: `${todayUtc}T00:00:00Z` }]);
    });
  });

  test.afterAll(async () => {
    try {
      await withAdminApi(async (api) => {
        // The group takes its receipts, and their values, with it; the fields
        // are only safe to drop afterwards.
        if (groupId) {
          await apiDeleteGroupById(api, String(groupId));
        }
        for (const id of Object.values(ids)) {
          if (id) {
            await apiDeleteCustomFieldById(api, id);
          }
        }
      });
    } catch {
      // Best-effort cleanup: never mask a real failure with a teardown error.
    }
  });

  test.beforeEach(async ({ page }) => {
    await stubTokenRefresh(page);
  });

  const isReceiptsRequest = (id: number) => (request: Request) =>
    request.method() === 'POST' && new URL(request.url()).pathname === `/api/receipt/group/${id}`;

  /** The custom field conditions the next receipts request carries. */
  async function nextConditions(page: Page, act: () => Promise<void>): Promise<unknown> {
    const request = page.waitForRequest(isReceiptsRequest(groupId));
    await act();
    return (await request).postDataJSON().filter.customFields;
  }

  async function gotoTable(page: Page): Promise<void> {
    await page.goto(`/receipts/group/${groupId}`);
    await expect(page.getByText(receipts.sales)).toBeVisible();
  }

  async function receiptNames(page: Page): Promise<string[]> {
    // The receipt name is the only link in a row.
    const names = await page.getByTestId('receipts-table').getByRole('link').allTextContents();
    return names.map((name) => name.trim()).sort();
  }

  async function openFilter(page: Page) {
    await page.getByTestId('receipts-filter').click();
    const dialog = page.getByRole('dialog').filter({ hasText: 'Filter Receipts' });
    await expect(dialog.getByTestId('receipt-filter-custom-fields')).toBeVisible();
    return dialog;
  }

  /** Checks [fields] in the picker, in order, then closes it with Escape. */
  async function addRows(page: Page, fields: string[]) {
    await page.getByTestId('receipt-filter-custom-field-add').click();
    const picker = page.getByTestId('custom-field-picker');
    await picker.getByLabel('Filter custom fields').fill(prefix);
    for (const name of fields) {
      await picker.getByRole('checkbox', { name, exact: true }).check();
    }
    await page.keyboard.press('Escape');
    await expect(picker).toBeHidden();
  }

  const row = (page: Page, name: string) =>
    page.getByTestId('custom-field-filter-row').filter({ hasText: name });

  /**
   * Picks [option] from a row's mat-select, then waits for its panel to close:
   * the closing panel still covers the dialog and can take the next click.
   */
  async function pickFromSelect(page: Page, name: string, label: string, option: string) {
    await row(page, name).getByLabel(label).click();
    await page.getByRole('option', { name: option, exact: true }).click();
    await expect(page.getByRole('listbox', { name: label, exact: true })).toHaveCount(0);
  }

  const pickOperation = (page: Page, name: string, operation: string) =>
    pickFromSelect(page, name, 'Operation', operation);

  const badge = (page: Page) => page.getByTestId('receipts-filter').locator('.mat-badge-content');

  test('the picker searches, filters by type, says when nothing matches, and closes alone', async ({ page }) => {
    await gotoTable(page);
    const dialog = await openFilter(page);
    await page.getByTestId('receipt-filter-custom-field-add').click();

    const picker = page.getByTestId('custom-field-picker');
    await expect(picker).toBeVisible();

    await picker.getByLabel('Filter custom fields').fill(prefix);
    await expect(picker.getByTestId('custom-field-picker-option')).toHaveCount(5);

    await picker.getByTestId('custom-field-picker-types').getByText('Yes/No', { exact: true }).click();
    await expect(picker.getByTestId('custom-field-picker-option')).toHaveCount(1);
    await expect(picker.getByRole('checkbox', { name: names.boolean, exact: true })).toBeVisible();

    await picker.getByLabel('Filter custom fields').fill(`${prefix}-no-such-field`);
    await expect(picker.getByTestId('custom-field-picker-empty')).toHaveText(
      `No custom fields match “${prefix}-no-such-field”`,
    );

    // Escape closes the picker only, not the Filter Receipts dialog under it.
    await page.keyboard.press('Escape');
    await expect(picker).toBeHidden();
    await expect(dialog).toBeVisible();
  });

  test('a text condition goes on the wire, narrows the table, and is chipped and clearable', async ({ page }) => {
    await gotoTable(page);
    const dialog = await openFilter(page);
    await addRows(page, [names.text]);

    await row(page, names.text).getByLabel(`${names.text} · Text`).fill('PRJ-2041');
    await expect(dialog.getByTestId('receipt-filter-applied-count')).toHaveText('1 filter applied');

    const sent = await nextConditions(page, () => dialog.getByTestId('dialog-submit-button').click());
    expect(sent).toEqual([{ customFieldId: ids.text, operation: 'CONTAINS', value: 'PRJ-2041' }]);

    await expect.poll(() => receiptNames(page)).toEqual([receipts.sales]);
    await expect(badge(page)).toHaveText('1');
    const chip = page.getByTestId(`receipt-filter-chip-custom_${ids.text}`);
    await expect(chip).toHaveText(new RegExp(`${names.text} contains PRJ-2041`));

    const cleared = await nextConditions(page, () =>
      page.getByTestId(`receipt-filter-chip-clear-custom_${ids.text}`).click(),
    );
    expect(cleared).toEqual([]);
    await expect(chip).toBeHidden();
    await expect.poll(() => receiptNames(page)).toHaveLength(4);
  });

  test('every type at once is typed on the wire and survives a reload', async ({ page }) => {
    await gotoTable(page);
    const dialog = await openFilter(page);
    await addRows(page, [names.text, names.select, names.currency, names.date, names.boolean]);

    await row(page, names.text).getByLabel(`${names.text} · Text`).fill('PRJ');

    // fill() rather than click(): the empty field's long floating label sits over
    // the input's centre, so a click lands on the label. Focus opens the panel.
    await row(page, names.select).getByRole('combobox', { name: `${names.select} · Select` }).fill('Sales');
    await page.getByRole('option', { name: 'Sales', exact: true }).click();

    await pickOperation(page, names.currency, 'Between');
    await row(page, names.currency).getByLabel(`Start ${names.currency}`).fill('10');
    await row(page, names.currency).getByLabel(`End ${names.currency}`).fill('100');

    await row(page, names.date).getByLabel(`${names.date} · Date`).fill('3/15/2024');
    await row(page, names.date).getByLabel(`${names.date} · Date`).press('Tab');

    await pickFromSelect(page, names.boolean, `${names.boolean} · Yes/No`, 'Yes');

    await expect(dialog.getByTestId('receipt-filter-applied-count')).toHaveText('5 filters applied');

    const sent = await nextConditions(page, () => dialog.getByTestId('dialog-submit-button').click());
    expect(sent).toEqual([
      { customFieldId: ids.text, operation: 'CONTAINS', value: 'PRJ' },
      { customFieldId: ids.select, operation: 'CONTAINS', value: [salesOptionId] },
      { customFieldId: ids.currency, operation: 'BETWEEN', value: [10, 100] },
      { customFieldId: ids.date, operation: 'EQUALS', value: '2024-03-15' },
      { customFieldId: ids.boolean, operation: 'EQUALS', value: true },
    ]);
    await expect.poll(() => receiptNames(page)).toEqual([receipts.sales]);
    await expect(badge(page)).toHaveText('5');

    await page.reload();
    await expect.poll(() => receiptNames(page)).toEqual([receipts.sales]);
    await expect(page.locator('[data-testid^="receipt-filter-chip-custom_"]')).toHaveCount(5);
    await expect(page.getByTestId(`receipt-filter-chip-custom_${ids.select}`)).toContainText(
      `${names.select} contains Sales`,
    );

    // The stored bare day is the same day in the datepicker, west of UTC.
    await openFilter(page);
    await expect(row(page, names.date).getByLabel(`${names.date} · Date`)).toHaveValue('3/15/2024');
  });

  test('"No" matches only receipts that say no, not ones with no value', async ({ page }) => {
    await gotoTable(page);
    const dialog = await openFilter(page);
    await addRows(page, [names.boolean]);

    await pickFromSelect(page, names.boolean, `${names.boolean} · Yes/No`, 'No');

    const sent = await nextConditions(page, () => dialog.getByTestId('dialog-submit-button').click());
    expect(sent).toEqual([{ customFieldId: ids.boolean, operation: 'EQUALS', value: false }]);
    await expect.poll(() => receiptNames(page)).toEqual([receipts.engineering]);
  });

  test('"Within current month" goes on the wire with no value', async ({ page }) => {
    await gotoTable(page);
    const dialog = await openFilter(page);
    await addRows(page, [names.date]);

    await pickOperation(page, names.date, 'Within current month');

    const sent = (await nextConditions(page, () =>
      dialog.getByTestId('dialog-submit-button').click(),
    )) as Record<string, unknown>[];
    expect(sent).toEqual([{ customFieldId: ids.date, operation: 'WITHIN_CURRENT_MONTH' }]);
    expect(sent[0]).not.toHaveProperty('value');
    await expect.poll(() => receiptNames(page)).toEqual([receipts.thisMonth]);
    await expect(page.getByTestId(`receipt-filter-chip-custom_${ids.date}`)).toContainText(
      `${names.date} within current month`,
    );
  });

  test.describe('a user who may not read the catalog', () => {
    const roleName = uniqueName('cff-no-catalog-role');
    const username = uniqueName('cff-no-catalog');
    const password = `${uniqueName('pw')}-Aa1!`;

    test.beforeAll(async () => {
      await withAdminApi(async (api) => {
        // Legacy User, minus every custom field permission.
        const roles = (await (await api.get('/api/role')).json()) as {
          id: number;
          name: string;
          scope: string;
          permissions: string[];
        }[];
        const legacyUser = roles.find((role) => role.name === 'Legacy User' && role.scope === 'APP')!;
        const role = await apiCreateRole(api, {
          name: roleName,
          scope: 'APP',
          permissions: legacyUser.permissions.filter((key) => !key.startsWith('app.custom-fields.')),
        });

        const res = await api.post('/api/user/', {
          data: { username, password, displayName: username, appRoleId: role.id, isDummyUser: false },
        });
        if (!res.ok()) {
          throw new Error(`create user failed: HTTP ${res.status()} ${await res.text()}`);
        }
      });
    });

    test.afterAll(async () => {
      try {
        await withAdminApi(async (api) => {
          await apiDeleteUserByName(api, username);
          await apiDeleteRoleByName(api, roleName, 'APP');
        });
      } catch {
        // Best-effort cleanup.
      }
    });

    test('has another account’s stored conditions dropped from the request, and kept', async ({ browser }) => {
      const context = await browser.newContext({ storageState: undefined, timezoneId: 'America/Los_Angeles' });
      const page = await context.newPage();
      try {
        await stubTokenRefresh(page);
        await page.goto('/auth/login');
        await page.getByLabel('Username').fill(username);
        await page.getByLabel('Password').fill(password);
        await page.getByRole('button', { name: 'Login' }).click();
        await expect(page).toHaveURL(/\/dashboard\/group\/\d+/, { timeout: 15_000 });

        const groups = await page.evaluate(async () => {
          const res = await fetch('/api/group/', { credentials: 'include' });
          return (await res.json()) as { id: number; isAllGroup: boolean }[];
        });
        const ownGroupId = groups.find((group) => !group.isAllGroup)!.id;

        await page.goto(`/receipts/group/${ownGroupId}`);
        await expect(page.getByTestId('receipts-filter')).toBeVisible();

        // What an administrator applied earlier in this browser: the persisted
        // filter is shared by every account that signs in here.
        const condition = { customFieldId: ids.text, operation: 'CONTAINS', value: 'PRJ' };
        await page.evaluate((stored) => {
          const slice = JSON.parse(localStorage.getItem('receiptTable') ?? '{}');
          slice.filter = { ...(slice.filter ?? {}), customFields: [stored] };
          localStorage.setItem('receiptTable', JSON.stringify(slice));
        }, condition);

        const request = page.waitForRequest(isReceiptsRequest(ownGroupId));
        const response = page.waitForResponse((res) => isReceiptsRequest(ownGroupId)(res.request()));
        await page.reload();
        expect((await request).postDataJSON().filter).not.toHaveProperty('customFields');
        expect((await response).status()).toBe(200);

        await expect(page.locator('[data-testid^="receipt-filter-chip-custom_"]')).toHaveCount(0);
        await expect(page.getByTestId('receipts-filter').locator('.mat-badge-content')).toBeHidden();

        // No section in the dialog, and applying it carries the conditions over.
        await page.getByTestId('receipts-filter').click();
        const dialog = page.getByRole('dialog').filter({ hasText: 'Filter Receipts' });
        await expect(dialog).toBeVisible();
        await expect(dialog.getByTestId('receipt-filter-custom-fields')).toHaveCount(0);

        const applied = page.waitForRequest(isReceiptsRequest(ownGroupId));
        await dialog.getByTestId('dialog-submit-button').click();
        expect((await applied).postDataJSON().filter).not.toHaveProperty('customFields');

        const stored = await page.evaluate(
          () => JSON.parse(localStorage.getItem('receiptTable') ?? '{}').filter?.customFields,
        );
        expect(stored).toEqual([condition]);
      } finally {
        await context.close();
      }
    });
  });
});
