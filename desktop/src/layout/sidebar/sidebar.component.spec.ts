import { OverlayContainer } from "@angular/cdk/overlay";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";
import { CUSTOM_ELEMENTS_SCHEMA, provideZonelessChangeDetection } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { MatMenuModule, MatMenuTrigger } from "@angular/material/menu";
import { MatSidenavModule } from "@angular/material/sidenav";
import { MatSnackBarModule } from "@angular/material/snack-bar";
import { By } from "@angular/platform-browser";
import { Router } from "@angular/router";
import { RouterTestingModule } from "@angular/router/testing";
import { NgxsModule, Store } from "@ngxs/store";
import { LayoutState } from "src/store/layout.state";
import { SetThemeMode } from "src/store/layout.state.actions";
import { ApiModule, Permission } from "../../open-api";
import { AuthState, FeatureConfigState, GroupState, SetSelectedGroupId } from "../../store";
import { SetAuthState, SetPermissions } from "../../store/auth.state.actions";
import { SidebarComponent } from "./sidebar.component";

describe("SidebarComponent", () => {
  let component: SidebarComponent;
  let fixture: ComponentFixture<SidebarComponent>;
  let store: Store;
  let overlayContainer: OverlayContainer;

  const login = () =>
    store.dispatch(
      new SetAuthState({ exp: Math.floor(Date.now() / 1000) + 3600 } as any)
    );

  const openMenu = async () => {
    await fixture.whenStable();
    const trigger = fixture.debugElement
      .query(By.directive(MatMenuTrigger))
      .injector.get(MatMenuTrigger);
    trigger.openMenu();
    await fixture.whenStable();
  };

  const menuText = (): string =>
    overlayContainer.getContainerElement().textContent ?? "";

  const queryTestId = (id: string) =>
    fixture.debugElement.query(By.css(`[data-testid="${id}"]`));

  const menuTrigger = () =>
    fixture.debugElement.query(By.directive(MatMenuTrigger)).injector.get(MatMenuTrigger);

  const appearanceSegment = (mode: string) =>
    overlayContainer
      .getContainerElement()
      .querySelector<HTMLButtonElement>(`[data-testid="appearance-${mode}"]`);

  beforeEach(async () => {
    await TestBed.configureTestingModule({
    schemas: [CUSTOM_ELEMENTS_SCHEMA],
    imports: [NgxsModule.forRoot([AuthState, LayoutState, GroupState, FeatureConfigState]),
        MatMenuModule,
        MatSnackBarModule,
        MatSidenavModule,
        RouterTestingModule,
        ApiModule, SidebarComponent],
    providers: [provideZonelessChangeDetection(), provideHttpClient(withXhr(), withInterceptorsFromDi())]
}).compileComponents();

    store = TestBed.inject(Store);
    overlayContainer = TestBed.inject(OverlayContainer);
    fixture = TestBed.createComponent(SidebarComponent);
    component = fixture.componentInstance;
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  it("reflects the active route's fullHeight data in isContentFullHeight", async () => {
    const router = TestBed.inject(Router);
    router.resetConfig([
      { path: "plain", children: [] },
      { path: "full", data: { fullHeight: true }, children: [] },
    ]);

    await router.navigateByUrl("/plain");
    await fixture.whenStable();
    expect(component.isContentFullHeight()).toBe(false);

    await router.navigateByUrl("/full");
    await fixture.whenStable();
    expect(component.isContentFullHeight()).toBe(true);
  });

  it("hides the admin manage menu items without the matching read permissions", async () => {
    login();
    await openMenu();

    const text = menuText();
    expect(text).not.toContain("Manage Categories");
    expect(text).not.toContain("Manage Tags");
    expect(text).not.toContain("Manage Groups");
    expect(text).not.toContain("Manage Custom Fields");
  });

  it("shows the admin manage menu items with the matching read permissions", async () => {
    login();
    store.dispatch(
      new SetPermissions(
        [
          "app.categories.read",
          "app.tags.read",
          "app.groups.read",
          "app.custom-fields.read",
        ],
        {}
      )
    );
    await openMenu();

    const text = menuText();
    expect(text).toContain("Manage Categories");
    expect(text).toContain("Manage Tags");
    expect(text).toContain("Manage Groups");
    expect(text).toContain("Manage Custom Fields");
  });

  it("hides User Settings without any settings read permission", async () => {
    login();
    await openMenu();

    expect(menuText()).not.toContain("User Settings");
  });

  it("shows User Settings with a settings read permission", async () => {
    login();
    store.dispatch(new SetPermissions(["app.account.read"], {}));
    await openMenu();

    expect(menuText()).toContain("User Settings");
  });

  it("hides System Settings without any System Settings tab read permission", async () => {
    login();
    store.dispatch(new SetPermissions([], {}));
    await openMenu();

    expect(menuText()).not.toContain("System Settings");
  });

  // One case per System Settings tab: holding just that tab's read key must
  // surface the entry, or the tab is only reachable by typing its URL.
  it.each([
    Permission.AppSystemSettingsRead,
    Permission.AppReceiptProcessingSettingsRead,
    Permission.AppPromptsRead,
    Permission.AppSystemEmailsRead,
    Permission.AppOidcProvidersRead,
    Permission.AppSystemTasksRead,
  ])("shows System Settings with only %s", async (permission) => {
    login();
    store.dispatch(new SetPermissions([permission], {}));
    await openMenu();

    expect(menuText()).toContain("System Settings");
  });

  describe("Appearance", () => {
    const modes = ["system", "light", "dark"];

    it("offers System, Light and Dark as radio items without any permission", async () => {
      login();
      store.dispatch(new SetPermissions([], {}));
      await openMenu();

      const group = overlayContainer
        .getContainerElement()
        .querySelector('[role="group"][aria-labelledby="rw-appearance-label"]');
      expect(group?.textContent).toContain("Appearance");
      for (const mode of modes) {
        const segment = appearanceSegment(mode);
        expect(segment).toBeTruthy();
        expect(segment!.getAttribute("role")).toBe("menuitemradio");
      }
      expect(appearanceSegment("system")!.textContent).toContain("System");
      expect(appearanceSegment("light")!.textContent).toContain("Light");
      expect(appearanceSegment("dark")!.textContent).toContain("Dark");
    });

    it("checks the stored mode, System by default", async () => {
      login();
      await openMenu();

      expect(modes.map((mode) => appearanceSegment(mode)!.getAttribute("aria-checked"))).toEqual([
        "true",
        "false",
        "false",
      ]);
    });

    it("stores the picked mode and keeps the menu open", async () => {
      login();
      await openMenu();

      appearanceSegment("dark")!.click();
      await fixture.whenStable();

      expect(store.selectSnapshot(LayoutState.themeMode)).toBe("dark");
      expect(menuTrigger().menuOpen).toBe(true);
      expect(appearanceSegment("dark")!.getAttribute("aria-checked")).toBe("true");
      expect(appearanceSegment("system")!.getAttribute("aria-checked")).toBe("false");
      expect(
        appearanceSegment("dark")!.classList.contains("rw-appearance__segment--selected")
      ).toBe(true);
    });

    it("follows a mode changed elsewhere", async () => {
      login();
      await openMenu();

      store.dispatch(new SetThemeMode("light"));
      await fixture.whenStable();

      expect(appearanceSegment("light")!.getAttribute("aria-checked")).toBe("true");
      expect(appearanceSegment("system")!.getAttribute("aria-checked")).toBe("false");
    });
  });

  it("gates the Add Receipt FAB on the selected group's create permission", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(new SetPermissions([], { 5: ["group.receipts.create"] }));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-receipt")).toBeTruthy();
    // create alone does not reveal Quick Scan.
    expect(queryTestId("sidebar-quick-scan")).toBeFalsy();
  });

  it("shows the Quick Scan FAB only with the selected group's quick-scan permission", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(
      new SetPermissions([], { 5: ["group.receipts.quick-scan"] })
    );
    await fixture.whenStable();

    expect(queryTestId("sidebar-quick-scan")).toBeTruthy();
    expect(queryTestId("sidebar-add-receipt")).toBeFalsy();
  });

  it("hides both FABs when the selected group grants neither permission", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(new SetPermissions([], { 5: [] }));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-receipt")).toBeFalsy();
    expect(queryTestId("sidebar-quick-scan")).toBeFalsy();
  });

  it("shows the Add Group FAB with the app group-create permission", async () => {
    login();
    store.dispatch(new SetPermissions([Permission.AppGroupsCreate], {}));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-group")).toBeTruthy();
  });

  it("hides the Add Group FAB without the app group-create permission", async () => {
    login();
    store.dispatch(new SetPermissions([], {}));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-group")).toBeFalsy();
  });

  it("hides the add FAB when the user holds none of the add permissions", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(new SetPermissions([], { 5: [] }));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-fab")).toBeFalsy();
  });

  it("shows the add FAB with the selected group's receipt-create permission", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(new SetPermissions([], { 5: ["group.receipts.create"] }));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-fab")).toBeTruthy();
  });

  it("shows the add FAB with the selected group's quick-scan permission", async () => {
    login();
    store.dispatch(new SetSelectedGroupId("5"));
    store.dispatch(new SetPermissions([], { 5: ["group.receipts.quick-scan"] }));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-fab")).toBeTruthy();
  });

  it("shows the add FAB with the app group-create permission", async () => {
    login();
    store.dispatch(new SetPermissions([Permission.AppGroupsCreate], {}));
    await fixture.whenStable();

    expect(queryTestId("sidebar-add-fab")).toBeTruthy();
  });
});
