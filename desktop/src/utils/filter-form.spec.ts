import { DestroyRef, EnvironmentInjector, createEnvironmentInjector } from "@angular/core";
import { TestBed } from "@angular/core/testing";
import { FormArray, FormGroup } from "@angular/forms";
import { FilterOperation } from "../open-api";
import { OperationsPipe } from "../shared-ui/receipt-filter/operations.pipe";
import { buildFieldFormGroup, listenForBetweenOperation, setupAutoOperationSelection } from "./filter-form";

describe("filter-form", () => {
  const firstNumberOperation = new OperationsPipe().transform("number", false)[0];

  let injector: ReturnType<typeof createEnvironmentInjector>;
  let destroyRef: DestroyRef;
  let form: FormGroup;

  // One number field wired the way the filter dialogs wire it: the BETWEEN
  // swap from the form builder, the auto-selection from the dialog.
  function buildForm(): FormGroup {
    const built = new FormGroup({ amount: buildFieldFormGroup(null, undefined, destroyRef) });
    listenForBetweenOperation(built, "amount", destroyRef);
    setupAutoOperationSelection(built, "", [{ key: "amount", label: "Amount", type: "number" }], destroyRef);
    return built;
  }

  const operation = () => form.get("amount.operation")!;
  const value = () => form.get("amount.value")!;

  beforeEach(() => {
    injector = createEnvironmentInjector([], TestBed.inject(EnvironmentInjector));
    destroyRef = injector.get(DestroyRef);
    form = buildForm();
  });

  afterEach(() => {
    if (!destroyRef.destroyed) {
      injector.destroy();
    }
  });

  describe("setupAutoOperationSelection", () => {
    it("picks the first operation for a field that never entered range mode", () => {
      value().setValue(10);

      expect(operation().value).toBe(firstNumberOperation);
    });

    // listenForBetweenOperation replaces the value control on each swap, so a
    // listener bound to the original control stopped hearing the field.
    it("still picks an operation after a BETWEEN round trip replaced the value control", () => {
      const original = value();

      operation().setValue(FilterOperation.Between);
      operation().setValue(null);
      expect(value()).not.toBe(original);

      value().setValue(10);

      expect(operation().value).toBe(firstNumberOperation);
    });

    it("still clears the operation when a replaced value control is emptied", () => {
      operation().setValue(FilterOperation.Between);
      operation().setValue(FilterOperation.Equals);

      value().setValue(10);
      value().setValue(null);

      expect(operation().value).toBeNull();
    });

    it("keeps BETWEEN when picking it swaps in an empty range", () => {
      operation().setValue(FilterOperation.Between);

      expect(value()).toBeInstanceOf(FormArray);
      expect(operation().value).toBe(FilterOperation.Between);
    });

    it("keeps the operation picked when leaving BETWEEN swaps in an empty control", () => {
      operation().setValue(FilterOperation.Between);
      operation().setValue(FilterOperation.GreaterThan);

      expect(value()).not.toBeInstanceOf(FormArray);
      expect(operation().value).toBe(FilterOperation.GreaterThan);
    });

    it("stops reacting once its DestroyRef is destroyed", () => {
      operation().setValue(FilterOperation.Between);
      operation().setValue(null);
      injector.destroy();

      value().setValue(10);

      expect(operation().value).toBeNull();
    });
  });

  describe("buildFieldFormGroup", () => {
    // The required rule only reacts to length-bearing values, so this uses a
    // text value; the BETWEEN round trip is what replaces the control.
    it("keeps the operation's required rule on the swapped value control", () => {
      const group = buildFieldFormGroup(null, undefined, destroyRef);
      const textForm = new FormGroup({ name: group });
      listenForBetweenOperation(textForm, "name", destroyRef);

      group.get("operation")!.setValue(FilterOperation.Between);
      group.get("operation")!.setValue(null);
      group.get("value")!.setValue("Coffee");

      expect(group.get("operation")!.hasError("required")).toBe(true);

      group.get("value")!.setValue("");

      expect(group.get("operation")!.valid).toBe(true);
    });
  });
});
