import { provideHttpClientTesting } from "@angular/common/http/testing";
import { CUSTOM_ELEMENTS_SCHEMA } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { ActivatedRoute } from "@angular/router";
import { NgxsModule } from "@ngxs/store";
import { PromptTableState } from "../../store/prompt-table.state";

import { PromptTableComponent } from "./prompt-table.component";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";

describe("PromptTableComponent", () => {
  let component: PromptTableComponent;
  let fixture: ComponentFixture<PromptTableComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
    schemas: [CUSTOM_ELEMENTS_SCHEMA],
    imports: [NgxsModule.forRoot([PromptTableState]), PromptTableComponent],
    providers: [{
            provide: ActivatedRoute,
            useValue: {
                snapshot: {
                    data: {
                        prompts: []
                    }
                }
            }
        }, provideHttpClient(withXhr(), withInterceptorsFromDi()), provideHttpClientTesting()]
})
      .compileComponents();

    fixture = TestBed.createComponent(PromptTableComponent);
    component = fixture.componentInstance;

  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });
});
