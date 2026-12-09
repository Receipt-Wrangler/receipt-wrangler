import { DestroyRef, EnvironmentInjector, createEnvironmentInjector } from "@angular/core";
import { TestBed } from "@angular/core/testing";
import { FormArray } from "@angular/forms";
import { CustomField, CustomFieldType, FilterOperation } from "../open-api";
import { buildCustomFieldFilterArray, buildCustomFieldFilterRow } from "./custom-field-filter-form";
import { toCustomFieldFilterConditions } from "./receipt-custom-field-filter";

function field(id: number, type: CustomFieldType, name = `Field ${id}`): CustomField {
  return { id, name, type, createdAt: "", options: [] };
}

describe("custom-field-filter-form", () => {
  let injector: ReturnType<typeof createEnvironmentInjector>;
  let destroyRef: DestroyRef;

  beforeEach(() => {
    // A child injector of its own, so a test can tear down "the dialog" and
    // check the rows stop reacting.
    injector = createEnvironmentInjector([], TestBed.inject(EnvironmentInjector));
    destroyRef = injector.get(DestroyRef);
  });

  afterEach(() => {
    if (!destroyRef.destroyed) {
      injector.destroy();
    }
  });

  describe("buildCustomFieldFilterRow", () => {
    it("builds an empty row that knows its field and type", () => {
      const row = buildCustomFieldFilterRow(field(4, CustomFieldType.Text), null, destroyRef);

      expect(row.getRawValue()).toEqual({
        customFieldId: 4,
        type: CustomFieldType.Text,
        condition: { operation: null, value: null },
      });
    });

    it("gives a SELECT row an array value", () => {
      const row = buildCustomFieldFilterRow(field(2, CustomFieldType.Select), null, destroyRef);

      expect(row.get("condition.value")).toBeInstanceOf(FormArray);
      expect(row.get("condition.value")?.value).toEqual([]);
    });

    it("picks the first operation once a value is entered, and clears it when emptied", () => {
      const row = buildCustomFieldFilterRow(field(1, CustomFieldType.Boolean), null, destroyRef);

      row.get("condition.value")?.setValue(false);
      expect(row.get("condition.operation")?.value).toBe(FilterOperation.Equals);

      row.get("condition.value")?.setValue(null);
      expect(row.get("condition.operation")?.value).toBeNull();
    });

    it("rejects TEXT longer than the server accepts, with a readable message", () => {
      const row = buildCustomFieldFilterRow(field(1, CustomFieldType.Text), null, destroyRef);
      const value = row.get("condition.value")!;

      value.setValue("x".repeat(256));
      expect(value.errors?.["maxLength"]).toBe("Must be 255 characters or fewer.");

      value.setValue("x".repeat(255));
      expect(value.valid).toBe(true);
    });

    it("counts TEXT length in code points, so emoji are not counted twice", () => {
      const row = buildCustomFieldFilterRow(field(1, CustomFieldType.Text), null, destroyRef);
      const value = row.get("condition.value")!;

      value.setValue("😀".repeat(255));
      expect(value.valid).toBe(true);

      value.setValue("😀".repeat(256));
      expect(value.errors?.["maxLength"]).toBe("Must be 255 characters or fewer.");
    });

    it("swaps in a range on BETWEEN for its own row only", () => {
      const first = buildCustomFieldFilterRow(field(1, CustomFieldType.Currency), null, destroyRef);
      const second = buildCustomFieldFilterRow(field(2, CustomFieldType.Currency), null, destroyRef);
      const array = new FormArray([first, second]);

      // Remove the row in front: an index-based key would now point the second
      // row's listener at a control that is no longer there.
      array.removeAt(0);
      second.get("condition.operation")?.setValue(FilterOperation.Between);

      expect(second.get("condition.value")).toBeInstanceOf(FormArray);
      expect(second.get("condition.value")?.value).toEqual([null, null]);
      expect(first.get("condition.value")).not.toBeInstanceOf(FormArray);
    });

    it("keeps its field and type through a form reset", () => {
      const row = buildCustomFieldFilterRow(field(3, CustomFieldType.Date), null, destroyRef);

      row.reset();

      expect(row.controls.customFieldId.value).toBe(3);
      expect(row.controls.type.value).toBe(CustomFieldType.Date);
    });

    it("stops reacting once its owner is destroyed", () => {
      const row = buildCustomFieldFilterRow(field(1, CustomFieldType.Text), null, destroyRef);

      injector.destroy();
      row.get("condition.value")?.setValue("abc");

      expect(row.get("condition.operation")?.value).toBeNull();
    });
  });

  describe("buildCustomFieldFilterArray", () => {
    const catalog = [
      field(1, CustomFieldType.Text),
      field(2, CustomFieldType.Select),
      field(3, CustomFieldType.Currency),
      field(4, CustomFieldType.Date),
      field(5, CustomFieldType.Boolean),
    ];

    it("round-trips stored conditions of every type back to the same conditions", () => {
      const stored = [
        { customFieldId: 1, operation: FilterOperation.Contains, value: "PRJ" },
        { customFieldId: 2, operation: FilterOperation.Contains, value: [7, 8] },
        { customFieldId: 3, operation: FilterOperation.Between, value: [10, 100] },
        { customFieldId: 4, operation: FilterOperation.Equals, value: "2026-09-30" },
        { customFieldId: 5, operation: FilterOperation.Equals, value: false },
      ];

      const array = buildCustomFieldFilterArray(stored, catalog, destroyRef);

      expect(toCustomFieldFilterConditions(array.getRawValue())).toEqual(stored);
    });

    it("gives a DATE row the local-midnight Date of its stored day, for the datepicker", () => {
      const array = buildCustomFieldFilterArray(
        [
          { customFieldId: 4, operation: FilterOperation.Between, value: ["2026-01-01", "2026-01-31"] },
        ],
        catalog,
        destroyRef
      );

      expect(array.at(0).get("condition.value")?.value).toEqual([new Date(2026, 0, 1), new Date(2026, 0, 31)]);
    });

    it("gives a WITHIN_CURRENT_MONTH row no value", () => {
      const array = buildCustomFieldFilterArray(
        [{ customFieldId: 4, operation: FilterOperation.WithinCurrentMonth }],
        catalog,
        destroyRef
      );

      expect(array.at(0).get("condition")?.value).toEqual({
        operation: FilterOperation.WithinCurrentMonth,
        value: null,
      });
    });

    it("leaves out a condition on a field the catalog does not have, and a repeated field", () => {
      const array = buildCustomFieldFilterArray(
        [
          { customFieldId: 9, operation: FilterOperation.Contains, value: "gone" },
          { customFieldId: 1, operation: FilterOperation.Contains, value: "a" },
          { customFieldId: 1, operation: FilterOperation.Equals, value: "b" },
        ],
        catalog,
        destroyRef
      );

      expect(array.length).toBe(1);
      expect(array.at(0).get("condition.value")?.value).toBe("a");
    });

    it("builds an empty array from no conditions", () => {
      expect(buildCustomFieldFilterArray(undefined, catalog, destroyRef).length).toBe(0);
    });
  });
});
