import { CustomFieldType, Item, ItemStatus, Receipt } from "../../open-api";
import {
  attachedCustomFields,
  buildItemRows,
  buildShareGroups,
  fromCents,
  itemAssignment,
  outstandingCents,
  sortComments,
  toCents,
} from "./receipt-preview.utils";

const PAYER = 1;
const ALEX = 2;
const RILEY = 3;

function item(partial: Partial<Item>): Item {
  return { name: "Item", amount: "0", receiptId: 1, status: ItemStatus.Open, ...partial };
}

function receipt(partial: Partial<Receipt>): Receipt {
  return {
    id: 1,
    name: "Green Valley Market",
    amount: "0",
    date: "2026-11-08T00:00:00Z",
    groupId: 5,
    paidByUserId: PAYER,
    status: "OPEN",
    categories: [],
    tags: [],
    customFields: [],
    receiptItems: [],
    comments: [],
    ...partial,
  } as Receipt;
}

describe("receipt preview utils", () => {
  describe("toCents / fromCents", () => {
    it("round-trips the API's decimal strings without float drift", () => {
      expect(toCents("18.99")).toBe(1899);
      expect(toCents("0.1") + toCents("0.2")).toBe(30);
      expect(fromCents(30)).toBe("0.30");
    });

    it("reads anything that is not a number as zero", () => {
      expect(toCents("")).toBe(0);
      expect(toCents(undefined)).toBe(0);
      expect(toCents("abc")).toBe(0);
    });
  });

  describe("buildShareGroups", () => {
    // 14.97 split three ways is stored as three linked items of their own amounts.
    const split = item({
      name: "Sourdough loaves (3)",
      amount: "14.97",
      linkedItems: [
        item({ amount: "4.99", chargedToUserId: PAYER }),
        item({ amount: "4.99", chargedToUserId: ALEX }),
        item({ amount: "4.99", chargedToUserId: RILEY, status: ItemStatus.Resolved }),
      ],
    });

    const full = receipt({
      amount: "60.00",
      receiptItems: [
        item({ name: "Granola bars", amount: "10.00", chargedToUserId: ALEX }),
        split,
        item({ name: "Salmon fillets", amount: "30.03", chargedToUserId: RILEY, status: ItemStatus.Resolved }),
        item({ name: "Paper towels", amount: "5.00" }),
      ],
    });

    it("groups charged items and split parts per person, the payer first", () => {
      const groups = buildShareGroups(full);

      expect(groups.map((group) => group.userId)).toEqual([PAYER, ALEX, RILEY]);
      expect(groups[1].items).toEqual([
        { name: "Granola bars", amount: "10.00", splitFrom: undefined },
        { name: "Item", amount: "4.99", splitFrom: { amount: "14.97", ways: 3 } },
      ]);
    });

    it("sums each person's total in cents and takes its share of the receipt", () => {
      const groups = buildShareGroups(full);
      const alex = groups.find((group) => group.userId === ALEX)!;
      const riley = groups.find((group) => group.userId === RILEY)!;

      expect(alex.total).toBe("14.99");
      expect(alex.percentage).toBe(24.98);
      expect(riley.total).toBe("35.02");
    });

    it("marks the payer, and gives each person the status their items share", () => {
      const groups = buildShareGroups(full);

      expect(groups.map((group) => [group.isPayer, group.status])).toEqual([
        [true, ItemStatus.Open],
        [false, ItemStatus.Open],
        [false, ItemStatus.Resolved],
      ]);
    });

    it("has no single status for a person whose items differ, and counts the resolved ones", () => {
      const [group] = buildShareGroups(
        receipt({
          amount: "30.00",
          receiptItems: [
            item({ amount: "10.00", chargedToUserId: ALEX }),
            item({ amount: "10.00", chargedToUserId: ALEX, status: ItemStatus.Resolved }),
            item({ amount: "10.00", chargedToUserId: ALEX, status: ItemStatus.Draft }),
          ],
        })
      );

      expect(group.status).toBeNull();
      expect(group.resolvedCount).toBe(1);
    });

    it("counts only other people's OPEN items as still owed", () => {
      // Alex's 14.99 is open; Riley resolved; the payer's own share is never owed.
      expect(outstandingCents(buildShareGroups(full))).toBe(1499);
    });

    it("does not count a draft item as owed, as the app's own summary does not", () => {
      const groups = buildShareGroups(
        receipt({
          amount: "20.00",
          receiptItems: [
            item({ amount: "10.00", chargedToUserId: ALEX, status: ItemStatus.Draft }),
            item({ amount: "10.00", chargedToUserId: ALEX }),
          ],
        })
      );

      expect(outstandingCents(groups)).toBe(1000);
    });

    it("leaves an item the server masked out of every group", () => {
      const masked = receipt({ amount: "5.00", receiptItems: [item({ amount: "5.00", chargedToUserId: undefined })] });

      expect(buildShareGroups(masked)).toEqual([]);
    });

    it("reports 0% rather than dividing by a zero receipt total", () => {
      const groups = buildShareGroups(
        receipt({ amount: "0", receiptItems: [item({ amount: "1.00", chargedToUserId: ALEX })] })
      );

      expect(groups[0].percentage).toBe(0);
    });
  });

  describe("itemAssignment", () => {
    it("names a split, a charge, or nobody", () => {
      expect(itemAssignment(item({ linkedItems: [item({}), item({})] }))).toEqual({ kind: "split", ways: 2 });
      expect(itemAssignment(item({ chargedToUserId: ALEX }))).toEqual({ kind: "charged", userId: ALEX });
      expect(itemAssignment(item({}))).toEqual({ kind: "unassigned" });
      expect(itemAssignment(item({ linkedItems: [] }))).toEqual({ kind: "unassigned" });
    });

    it("builds one row per top-level item", () => {
      const rows = buildItemRows(receipt({ receiptItems: [item({ name: "A", amount: "1.00" })] }));

      expect(rows).toEqual([{ name: "A", amount: "1.00", assignment: { kind: "unassigned" } }]);
    });
  });

  describe("sortComments", () => {
    it("orders oldest first, by time and then id", () => {
      const sorted = sortComments([
        { id: 3, comment: "c", receiptId: 1, userId: 1, createdAt: "2026-11-09T09:15:00Z" },
        { id: 2, comment: "b", receiptId: 1, userId: 1, createdAt: "2026-11-08T18:20:00Z" },
        { id: 1, comment: "a", receiptId: 1, userId: 1, createdAt: "2026-11-08T18:20:00Z" },
      ]);

      expect(sorted.map((comment) => comment.id)).toEqual([1, 2, 3]);
    });

    it("tolerates a missing list", () => {
      expect(sortComments(undefined)).toEqual([]);
    });

    // Go trims trailing zeros from the fraction, so text order puts ":00.1Z" first.
    it("compares times as instants, whatever their fraction's width", () => {
      const sorted = sortComments([
        { id: 1, comment: "later", receiptId: 1, userId: 1, createdAt: "2026-11-08T18:20:00.1Z" },
        { id: 2, comment: "earlier", receiptId: 1, userId: 1, createdAt: "2026-11-08T18:20:00Z" },
      ]);

      expect(sorted.map((comment) => comment.comment)).toEqual(["earlier", "later"]);
    });

    it("compares times written in different offsets as instants", () => {
      // 01:50-04:00 is 05:50Z, twenty minutes before 01:10-05:00 (06:10Z).
      const sorted = sortComments([
        { id: 1, comment: "later", receiptId: 1, userId: 1, createdAt: "2026-11-01T01:10:00-05:00" },
        { id: 2, comment: "earlier", receiptId: 1, userId: 1, createdAt: "2026-11-01T01:50:00-04:00" },
      ]);

      expect(sorted.map((comment) => comment.comment)).toEqual(["earlier", "later"]);
    });
  });

  describe("attachedCustomFields", () => {
    const paymentMethod = { id: 7, name: "Payment Method", type: CustomFieldType.Select, options: [] };
    const reimbursable = { id: 8, name: "Reimbursable", type: CustomFieldType.Boolean };

    it("lists each attached field once, saying whether it holds a value", () => {
      const fields = attachedCustomFields(
        receipt({
          customFields: [
            { id: 1, receiptId: 1, customFieldId: 7, customField: paymentMethod, selectValue: 3 },
            { id: 2, receiptId: 1, customFieldId: 7, customField: paymentMethod, selectValue: 4 },
            { id: 3, receiptId: 1, customFieldId: 8, customField: reimbursable },
          ] as any,
        })
      );

      expect(fields.map((field) => [field.field.name, field.hasValue])).toEqual([
        ["Payment Method", true],
        ["Reimbursable", false],
      ]);
    });

    it("skips a value that arrived without its definition", () => {
      const fields = attachedCustomFields(
        receipt({ customFields: [{ id: 1, receiptId: 1, customFieldId: 7, stringValue: "x" }] as any })
      );

      expect(fields).toEqual([]);
    });
  });
});
