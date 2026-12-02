import { Comment, CustomField, CustomFieldValue, Item, ItemStatus, Receipt } from "../../open-api";
import { customFieldValueIsSet } from "../custom-field-cell/custom-field-cell.component";

/*
 * Pure helpers behind the receipt preview panel. Unlike the receipt form's
 * share and item lists, which are bound to a FormGroup and the route, these read
 * a plain `Receipt` as `GET /receipt/{id}` returns it, so the panel can show any
 * receipt on the page without building a form.
 */

/** One share in a person's group: a charged item, or their part of a split one. */
export interface PreviewShareItem {
  name: string;
  amount: string;
  /** Set for a split (linked) item: the item it was split from. */
  splitFrom?: { amount: string; ways: number };
}

/** Everything one person is charged on the receipt, as the share list groups it. */
export interface PreviewShareGroup {
  userId: number;
  items: PreviewShareItem[];
  /** Decimal string, as the API sends amounts, ready for `customCurrency`. */
  total: string;
  /** Share of the receipt total, rounded to two places like the share list's. */
  percentage: number;
  /** The receipt's payer; their share is what they covered themselves. */
  isPayer: boolean;
  /** The status every one of their items has, or null when their items differ. */
  status: ItemStatus | null;
  /** How many of their items are RESOLVED, for when the statuses differ. */
  resolvedCount: number;
  /** What is still OPEN of their total, in cents. */
  openCents: number;
}

export type PreviewItemAssignment =
  | { kind: "split"; ways: number }
  | { kind: "charged"; userId: number }
  | { kind: "unassigned" };

export interface PreviewItemRow {
  name: string;
  amount: string;
  assignment: PreviewItemAssignment;
}

export interface PreviewCustomField {
  field: CustomField;
  /** Whether the receipt holds a value for it; an empty one is still attached. */
  hasValue: boolean;
}

/**
 * Amounts are summed in integer cents: they arrive as decimal strings, and
 * adding them as floats drifts by a cent across a long receipt.
 */
export function toCents(amount: string | number | null | undefined): number {
  const value = Number(amount);
  return Number.isFinite(value) ? Math.round(value * 100) : 0;
}

export function fromCents(cents: number): string {
  return (cents / 100).toFixed(2);
}

/**
 * Groups the receipt's shares by person, the same way the receipt form's share
 * list does: an item charged to someone counts in full, and a split item counts
 * through its linked items, each carrying that person's part. The payer comes
 * first, then everyone else in the order they first appear.
 *
 * An item whose `chargedToUserId` the server masked (a member the viewer may not
 * see) has no one to group under, so it shows only in the items list.
 */
export function buildShareGroups(receipt: Receipt): PreviewShareGroup[] {
  const groups = new Map<
    number,
    { items: PreviewShareItem[]; cents: number; openCents: number; statuses: Set<ItemStatus>; resolvedCount: number }
  >();

  const add = (userId: number | undefined, item: Item, splitFrom?: PreviewShareItem["splitFrom"]) => {
    if (userId === undefined || userId === null) {
      return;
    }

    const cents = toCents(item.amount);
    const group = groups.get(userId) ?? { items: [], cents: 0, openCents: 0, statuses: new Set(), resolvedCount: 0 };
    group.items.push({ name: item.name, amount: item.amount, splitFrom });
    group.cents += cents;
    group.openCents += item.status === ItemStatus.Open ? cents : 0;
    group.resolvedCount += item.status === ItemStatus.Resolved ? 1 : 0;
    group.statuses.add(item.status);
    groups.set(userId, group);
  };

  for (const item of receipt.receiptItems ?? []) {
    add(item.chargedToUserId, item);

    const linked = item.linkedItems ?? [];
    for (const part of linked) {
      add(part.chargedToUserId, part, { amount: item.amount, ways: linked.length });
    }
  }

  const receiptCents = toCents(receipt.amount);

  return Array.from(groups.entries())
    .map(([userId, group]) => ({
      userId,
      items: group.items,
      total: fromCents(group.cents),
      percentage: receiptCents > 0 ? Math.round((group.cents / receiptCents) * 10000) / 100 : 0,
      isPayer: userId === receipt.paidByUserId,
      status: group.statuses.size === 1 ? [...group.statuses][0] : null,
      resolvedCount: group.resolvedCount,
      openCents: group.openCents,
    }))
    .sort((a, b) => Number(b.isPayer) - Number(a.isPayer));
}

/**
 * What is still owed to the payer: everyone else's OPEN items. The same rule as
 * the app's who-owes-whom summary (`api/internal/handlers/users.go`), which
 * counts OPEN items charged to someone other than the payer — so a DRAFT item is
 * not owed yet, and the payer's own share never is.
 */
export function outstandingCents(groups: PreviewShareGroup[]): number {
  return groups
    .filter((group) => !group.isPayer)
    .reduce((sum, group) => sum + group.openCents, 0);
}

/** Who an item is on: split between people, charged to one, or no one yet. */
export function itemAssignment(item: Item): PreviewItemAssignment {
  const ways = item.linkedItems?.length ?? 0;
  if (ways > 0) {
    return { kind: "split", ways };
  }

  if (item.chargedToUserId !== undefined && item.chargedToUserId !== null) {
    return { kind: "charged", userId: item.chargedToUserId };
  }

  return { kind: "unassigned" };
}

export function buildItemRows(receipt: Receipt): PreviewItemRow[] {
  return (receipt.receiptItems ?? []).map((item) => ({
    name: item.name,
    amount: item.amount,
    assignment: itemAssignment(item),
  }));
}

/**
 * Comments oldest first, so the newest reads last, as on the receipt page. The
 * API returns them in insertion order already; sorting makes that a guarantee.
 *
 * Times compare as instants, never as text: Go trims trailing zeros from the
 * fraction (`…:00Z` beside `…:00.1Z`), and a server off UTC writes its own offset,
 * so the strings do not sort chronologically. Comments in the same millisecond
 * (or without a time) fall back to id, which is insertion order.
 */
export function sortComments(comments: Comment[] | null | undefined): Comment[] {
  const instant = (comment: Comment) => Date.parse(comment.createdAt ?? "") || 0;
  return [...(comments ?? [])].sort((a, b) => instant(a) - instant(b) || a.id - b.id);
}

/**
 * Each custom field attached to the receipt, once, in the order the receipt
 * holds them. The definition rides on every value (the API always sends it), so
 * no catalog lookup is needed and no permission gate applies.
 */
export function attachedCustomFields(receipt: Receipt): PreviewCustomField[] {
  const values = (receipt.customFields ?? []) as CustomFieldValue[];
  const fields: PreviewCustomField[] = [];
  const seen = new Set<number>();

  for (const value of values) {
    const field = value.customField;
    if (!field || seen.has(field.id)) {
      continue;
    }

    seen.add(field.id);
    fields.push({
      field,
      hasValue: values.some(
        (candidate) => candidate.customFieldId === field.id && customFieldValueIsSet(candidate, field.type)
      ),
    });
  }

  return fields;
}
