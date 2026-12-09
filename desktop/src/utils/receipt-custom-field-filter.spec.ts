import { MAX_CUSTOM_FIELD_FILTERS } from "../constants/custom-field-filter.constant";
import { CustomField, CustomFieldType, FilterOperation, ReceiptPagedRequestFilter } from "../open-api";
import {
  CustomFieldFilterRowValue,
  countActiveReceiptFilterEntries,
  customFieldFilterOperations,
  reconcileCustomFieldFilters,
  toCustomFieldFilterCondition,
  toCustomFieldFilterConditions,
  withPermittedCustomFieldFilters,
} from "./receipt-custom-field-filter";

function row(
  type: CustomFieldType,
  operation: string | null | undefined,
  value: unknown,
  customFieldId = 1,
): CustomFieldFilterRowValue {
  return { customFieldId, type, condition: { operation, value } };
}

function field(id: number, type: CustomFieldType, name = `Field ${id}`): CustomField {
  return { id, name, type, createdAt: "", options: [] };
}

describe("receipt-custom-field-filter", () => {
  describe("customFieldFilterOperations", () => {
    it("allows exactly the operations the server accepts per type", () => {
      expect(customFieldFilterOperations(CustomFieldType.Text)).toEqual([
        FilterOperation.Contains,
        FilterOperation.Equals,
      ]);
      expect(customFieldFilterOperations(CustomFieldType.Select)).toEqual([FilterOperation.Contains]);
      expect(customFieldFilterOperations(CustomFieldType.Boolean)).toEqual([FilterOperation.Equals]);
      expect(customFieldFilterOperations(CustomFieldType.Currency)).toEqual(
        expect.arrayContaining([
          FilterOperation.Equals,
          FilterOperation.GreaterThan,
          FilterOperation.LessThan,
          FilterOperation.Between,
        ])
      );
      expect(customFieldFilterOperations(CustomFieldType.Currency)).not.toContain(
        FilterOperation.WithinCurrentMonth
      );
      expect(customFieldFilterOperations(CustomFieldType.Date)).toContain(FilterOperation.WithinCurrentMonth);
    });
  });

  describe("toCustomFieldFilterCondition", () => {
    it("omits a row with no operation, or one its type does not allow", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, null, "abc"))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Between, "abc"))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Boolean, FilterOperation.Contains, true))).toBeNull();
      expect(toCustomFieldFilterCondition(null)).toBeNull();
      expect(toCustomFieldFilterCondition({ ...row(CustomFieldType.Text, "EQUALS", "a"), customFieldId: 0 })).toBeNull();
    });

    it("sends TEXT as given, and omits blank or over-long text", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Contains, "PRJ"))).toEqual({
        customFieldId: 1,
        operation: FilterOperation.Contains,
        value: "PRJ",
      });
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Equals, "   "))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Equals, "x".repeat(256)))).toBeNull();
      expect(
        toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Equals, "x".repeat(255)))?.value
      ).toHaveLength(255);
    });

    // The server counts runes, so an emoji is one character, not two code units.
    it("measures TEXT length in code points, as the server does", () => {
      const longest = "😀".repeat(255);

      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Equals, longest))?.value).toBe(longest);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Text, FilterOperation.Equals, longest + "😀"))).toBeNull();
    });

    it("sends SELECT as distinct numeric option ids, and omits an empty pick", () => {
      expect(
        toCustomFieldFilterCondition(row(CustomFieldType.Select, FilterOperation.Contains, [2, "3", 2, 0, "x"]))
      ).toEqual({ customFieldId: 1, operation: FilterOperation.Contains, value: [2, 3] });
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Select, FilterOperation.Contains, []))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Select, FilterOperation.Contains, 2))).toBeNull();
    });

    it("sends CURRENCY as a number, reading a numeric string and a comma decimal", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.GreaterThan, 12.5))?.value).toBe(12.5);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, " 9 "))?.value).toBe(9);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, "9,5"))?.value).toBe(9.5);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, 0))?.value).toBe(0);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, "abc"))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, ""))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Equals, 1e15))).toBeNull();
    });

    it("sends a CURRENCY range as an ordered pair, and omits a half-filled or reversed one", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Between, [10, "100"]))?.value).toEqual([10, 100]);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Between, [10, null]))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Between, [100, 10]))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Currency, FilterOperation.Between, 10))).toBeNull();
    });

    it("sends DATE as the picked local day, from a Date or a stored day", () => {
      // A datepicker writes local midnight of the picked day.
      expect(
        toCustomFieldFilterCondition(row(CustomFieldType.Date, FilterOperation.Equals, new Date(2026, 8, 30)))?.value
      ).toBe("2026-09-30");
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Date, FilterOperation.LessThan, "2026-01-02"))?.value).toBe(
        "2026-01-02"
      );
      expect(
        toCustomFieldFilterCondition(
          row(CustomFieldType.Date, FilterOperation.Between, [new Date(2026, 0, 1), new Date(2026, 0, 31)])
        )?.value
      ).toEqual(["2026-01-01", "2026-01-31"]);
    });

    it("omits an invalid DATE rather than sending NaN-NaN-NaN", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Date, FilterOperation.Equals, new Date("nope")))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Date, FilterOperation.Equals, "not a day"))).toBeNull();
      expect(
        toCustomFieldFilterCondition(
          row(CustomFieldType.Date, FilterOperation.Between, [new Date(2026, 0, 31), new Date(2026, 0, 1)])
        )
      ).toBeNull();
    });

    it("sends WITHIN_CURRENT_MONTH with no value key at all", () => {
      const condition = toCustomFieldFilterCondition(
        row(CustomFieldType.Date, FilterOperation.WithinCurrentMonth, [new Date(), new Date()])
      );

      expect(condition).toEqual({ customFieldId: 1, operation: FilterOperation.WithinCurrentMonth });
      expect(condition).not.toHaveProperty("value");
    });

    it("keeps BOOLEAN false, which excludes receipts as much as true does", () => {
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Boolean, FilterOperation.Equals, false))).toEqual({
        customFieldId: 1,
        operation: FilterOperation.Equals,
        value: false,
      });
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Boolean, FilterOperation.Equals, true))?.value).toBe(true);
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Boolean, FilterOperation.Equals, null))).toBeNull();
      expect(toCustomFieldFilterCondition(row(CustomFieldType.Boolean, FilterOperation.Equals, "true"))).toBeNull();
    });
  });

  describe("toCustomFieldFilterConditions", () => {
    it("keeps complete rows in order, one per field, and drops the rest", () => {
      const conditions = toCustomFieldFilterConditions([
        row(CustomFieldType.Text, FilterOperation.Contains, "a", 3),
        row(CustomFieldType.Text, null, "", 4),
        row(CustomFieldType.Boolean, FilterOperation.Equals, false, 1),
        row(CustomFieldType.Text, FilterOperation.Equals, "b", 3),
      ]);

      expect(conditions.map((condition) => condition.customFieldId)).toEqual([3, 1]);
      expect(conditions[0].value).toBe("a");
    });

    it("caps the list at the server's limit", () => {
      const rows = Array.from({ length: MAX_CUSTOM_FIELD_FILTERS + 5 }, (_, index) =>
        row(CustomFieldType.Text, FilterOperation.Contains, "x", index + 1)
      );

      expect(toCustomFieldFilterConditions(rows)).toHaveLength(MAX_CUSTOM_FIELD_FILTERS);
    });

    it("reads a missing list as none", () => {
      expect(toCustomFieldFilterConditions(undefined)).toEqual([]);
    });
  });

  describe("reconcileCustomFieldFilters", () => {
    const catalog = [field(1, CustomFieldType.Text), field(2, CustomFieldType.Boolean)];

    it("drops a condition on a deleted field, or one its type no longer allows", () => {
      expect(
        reconcileCustomFieldFilters(
          [
            { customFieldId: 1, operation: FilterOperation.Contains, value: "a" },
            { customFieldId: 9, operation: FilterOperation.Contains, value: "gone" },
            { customFieldId: 2, operation: FilterOperation.Between, value: [1, 2] },
            { customFieldId: 2, operation: FilterOperation.Equals, value: false },
          ],
          catalog
        )
      ).toEqual([
        { customFieldId: 1, operation: FilterOperation.Contains, value: "a" },
        { customFieldId: 2, operation: FilterOperation.Equals, value: false },
      ]);
    });

    it("keeps the first condition per field", () => {
      expect(
        reconcileCustomFieldFilters(
          [
            { customFieldId: 1, operation: FilterOperation.Contains, value: "a" },
            { customFieldId: 1, operation: FilterOperation.Equals, value: "b" },
          ],
          catalog
        )
      ).toEqual([{ customFieldId: 1, operation: FilterOperation.Contains, value: "a" }]);
    });

    it("reads a missing list as none", () => {
      expect(reconcileCustomFieldFilters(undefined, catalog)).toEqual([]);
    });
  });

  describe("withPermittedCustomFieldFilters", () => {
    const filter: ReceiptPagedRequestFilter = {
      name: { operation: FilterOperation.Contains, value: "x" },
      customFields: [{ customFieldId: 1, operation: FilterOperation.Contains, value: "a" }],
    } as ReceiptPagedRequestFilter;

    it("leaves the filter alone for a user who may filter by custom fields", () => {
      expect(withPermittedCustomFieldFilters(filter, true)).toBe(filter);
    });

    it("returns a copy without the conditions otherwise, never mutating the original", () => {
      const stripped = withPermittedCustomFieldFilters(filter, false);

      expect(stripped).not.toHaveProperty("customFields");
      expect(stripped?.name).toBe(filter.name);
      expect(filter.customFields).toHaveLength(1);
    });

    it("passes an absent filter, or one without conditions, through", () => {
      const plain = { name: filter.name } as ReceiptPagedRequestFilter;

      expect(withPermittedCustomFieldFilters(undefined, false)).toBeUndefined();
      expect(withPermittedCustomFieldFilters(plain, false)).toBe(plain);
    });
  });

  describe("countActiveReceiptFilterEntries", () => {
    it("counts the built-in fields that narrow the result set, and never the custom conditions", () => {
      expect(
        countActiveReceiptFilterEntries({
          name: { operation: FilterOperation.Contains, value: "x" },
          amount: { operation: FilterOperation.Equals, value: 0 },
          date: { operation: FilterOperation.WithinCurrentMonth, value: null },
          tags: { operation: null, value: [] },
          customFields: [{ customFieldId: 1, operation: FilterOperation.Contains, value: "a" }],
        } as ReceiptPagedRequestFilter)
      ).toBe(3);
    });

    it("reads a missing filter as nothing applied", () => {
      expect(countActiveReceiptFilterEntries(undefined)).toBe(0);
    });
  });
});
