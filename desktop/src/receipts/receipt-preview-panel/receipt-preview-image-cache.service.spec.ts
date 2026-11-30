import { provideHttpClient } from "@angular/common/http";
import { provideHttpClientTesting } from "@angular/common/http/testing";
import { TestBed } from "@angular/core/testing";
import { firstValueFrom, of, Subject, throwError } from "rxjs";
import type { MockInstance } from "vitest";
import { FileDataView, ReceiptImageService } from "../../open-api";
import { PREVIEW_IMAGE_CACHE_SIZE, ReceiptPreviewImageCache } from "./receipt-preview-image-cache.service";

function view(id: number): FileDataView {
  return { id, createdAt: "", encodedImage: `data:image/png;base64,${id}`, name: `IMG_${id}.png` };
}

describe("ReceiptPreviewImageCache", () => {
  let cache: ReceiptPreviewImageCache;
  let getReceiptImageById: MockInstance;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [ReceiptPreviewImageCache, provideHttpClient(), provideHttpClientTesting()],
    });

    cache = TestBed.inject(ReceiptPreviewImageCache);
    getReceiptImageById = vi
      .spyOn(TestBed.inject(ReceiptImageService), "getReceiptImageById")
      .mockImplementation(((id: number) => of(view(id))) as any);
  });

  it("fetches an image once and serves it from the cache after", async () => {
    expect(await firstValueFrom(cache.get(4))).toEqual(view(4));
    expect(await firstValueFrom(cache.get(4))).toEqual(view(4));

    expect(getReceiptImageById).toHaveBeenCalledTimes(1);
    expect(cache.peek(4)).toEqual(view(4));
  });

  it("peeks nothing for an image that has not loaded yet", () => {
    const pending = new Subject<FileDataView>();
    getReceiptImageById.mockReturnValue(pending as any);

    cache.get(4).subscribe();

    expect(cache.peek(4)).toBeUndefined();
    pending.next(view(4));
    expect(cache.peek(4)).toEqual(view(4));
  });

  it("lets a request finish into the cache after its subscriber leaves", () => {
    const pending = new Subject<FileDataView>();
    getReceiptImageById.mockReturnValue(pending as any);

    cache.get(4).subscribe().unsubscribe();
    pending.next(view(4));

    expect(cache.peek(4)).toEqual(view(4));
  });

  it("resolves a failed fetch to null and forgets it, so the next look retries", async () => {
    getReceiptImageById.mockReturnValueOnce(throwError(() => new Error("boom")) as any);

    expect(await firstValueFrom(cache.get(4))).toBeNull();
    expect(await firstValueFrom(cache.get(4))).toEqual(view(4));
    expect(getReceiptImageById).toHaveBeenCalledTimes(2);
  });

  it("counts a peek as use, so an image shown from the cache is not evicted first", async () => {
    for (let id = 1; id <= PREVIEW_IMAGE_CACHE_SIZE; id++) {
      await firstValueFrom(cache.get(id));
    }
    // The panel shows a hit straight from peek(), without calling get().
    cache.peek(1);
    await firstValueFrom(cache.get(PREVIEW_IMAGE_CACHE_SIZE + 1));

    expect(cache.peek(1)).toBeDefined();
    expect(cache.peek(2)).toBeUndefined();
  });

  it("drops the least recently used image once full", async () => {
    for (let id = 1; id <= PREVIEW_IMAGE_CACHE_SIZE; id++) {
      await firstValueFrom(cache.get(id));
    }
    // Touching 1 makes 2 the oldest.
    await firstValueFrom(cache.get(1));
    await firstValueFrom(cache.get(PREVIEW_IMAGE_CACHE_SIZE + 1));

    expect(cache.peek(1)).toBeDefined();
    expect(cache.peek(2)).toBeUndefined();
    expect(cache.peek(PREVIEW_IMAGE_CACHE_SIZE + 1)).toBeDefined();
  });
});
