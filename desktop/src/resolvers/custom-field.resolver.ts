import { inject } from "@angular/core";
import { ResolveFn } from "@angular/router";
import { Store } from "@ngxs/store";
import { map, Observable, of } from "rxjs";
import { CustomField, CustomFieldService, Permission } from "../open-api/index";
import { AuthState } from "../store";

/**
 * Whether the caller may read the custom field catalog at all.
 *
 * Exported because an empty resolved catalog is ambiguous — it means either "no
 * custom fields exist" or "this user may not read them" — and a consumer that
 * treats the second case as the first will discard state it should have left
 * alone. Callers ask this instead of inferring it from an empty array, and both
 * sides read one predicate so they cannot drift.
 */
export function canReadCustomFieldCatalog(store: Store): boolean {
  return store.selectSnapshot(
    AuthState.hasAppPermission(Permission.AppCustomFieldsRead)
  );
}

/**
 * The whole custom field catalog, options included. Shared by the resolver and
 * anything that has to refresh the catalog in place (the receipt filter, after
 * creating a field), so the two cannot drift on how it is requested. The caller
 * is responsible for the `app.custom-fields.read` check.
 */
export function fetchCustomFieldCatalog(customFieldService: CustomFieldService): Observable<CustomField[]> {
  return customFieldService.getPagedCustomFields({
    page: 1,
    pageSize: -1,
    orderBy: "name",
    sortDirection: "desc"
  }).pipe(
    map((data) => data.data as CustomField[])
  );
}

export const customFieldResolverFn: ResolveFn<Observable<CustomField[]>> = (route, state) => {
  const customFieldService = inject(CustomFieldService);
  const store = inject(Store);

  // The custom field catalog is admin-only (app.custom-fields.read). Skip the call
  // for users without it so opening a receipt doesn't 403 (and log them out); the
  // receipt itself carries the definitions for its own custom fields so values
  // still render.
  if (!canReadCustomFieldCatalog(store)) {
    return of([]);
  }

  return fetchCustomFieldCatalog(customFieldService);
};
