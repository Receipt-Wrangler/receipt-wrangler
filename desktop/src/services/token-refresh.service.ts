import { Injectable } from "@angular/core";
import { Router } from "@angular/router";
import { Store } from "@ngxs/store";
import { catchError, finalize, map, Observable, shareReplay, tap, throwError } from "rxjs";
import { AuthService, Claims } from "../open-api";
import { Logout, SetAuthState } from "../store";

/**
 * The persisted `layout` slice (LayoutState) holds per-device UI settings, the Appearance choice
 * among them, not session data. Clearing it would put the login page, and the next boot, back on
 * System until something dispatched again.
 */
const DEVICE_SETTINGS_STORAGE_KEY = "layout";

@Injectable({
  providedIn: "root",
})
export class TokenRefreshService {
  private refreshInFlight$: Observable<Claims> | null = null;

  constructor(
    private authService: AuthService,
    private store: Store,
    private router: Router,
  ) {}

  public refreshToken(): Observable<Claims> {
    if (this.refreshInFlight$) {
      return this.refreshInFlight$;
    }

    this.refreshInFlight$ = this.authService.getNewRefreshToken().pipe(
      map((response) => response as Claims),
      tap((claims) => {
        this.store.dispatch(new SetAuthState(claims));
      }),
      catchError((err) => {
        this.store.dispatch(new Logout());
        try {
          // Remove every other key rather than clear() and write the settings back: nothing is
          // written, so nothing can fail after the Appearance choice is already gone. The keys are
          // snapshotted first, since removing one renumbers `localStorage.key(i)`.
          Object.keys(localStorage)
            .filter((key) => key !== DEVICE_SETTINGS_STORAGE_KEY)
            .forEach((key) => localStorage.removeItem(key));
        } catch {
          // Storage that refuses access must not keep a signed-out user off the login page.
        }
        this.router.navigate(["/auth/login"]);
        return throwError(() => err);
      }),
      finalize(() => {
        this.refreshInFlight$ = null;
      }),
      shareReplay(1),
    );

    return this.refreshInFlight$;
  }
}
