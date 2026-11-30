import { inject, Injectable } from "@angular/core";
import { catchError, Observable, of, shareReplay, tap } from "rxjs";
import { FileDataView, ReceiptImageService } from "../../open-api";

/** How many images the cache keeps; each is a full-size base64 data URI. */
export const PREVIEW_IMAGE_CACHE_SIZE = 30;

interface CacheEntry {
  request: Observable<FileDataView | null>;
  value?: FileDataView;
}

/**
 * The receipt preview panel's images, fetched once per page.
 *
 * There is no thumbnail endpoint: `GET /receiptImage/{id}` returns the full image
 * (and converts a PDF on every call), so stepping back and forth through the
 * table must not refetch what it has already shown. Provided by the receipts
 * table, so it lives exactly as long as the page, and bounded, least recently
 * used first, so a long session does not hold every image it ever previewed.
 *
 * A failed fetch resolves to null (the panel shows a broken-image tile) and is
 * forgotten, so the next preview of that receipt tries again.
 */
@Injectable()
export class ReceiptPreviewImageCache {
  private readonly receiptImageService = inject(ReceiptImageService);

  private readonly entries = new Map<number, CacheEntry>();

  /**
   * The image if it has already loaded, without starting a request. The panel
   * shows a hit straight from here, so a peek counts as use just as a get does.
   */
  public peek(fileId: number): FileDataView | undefined {
    return this.touch(fileId)?.value;
  }

  public get(fileId: number): Observable<FileDataView | null> {
    const cached = this.touch(fileId);
    if (cached) {
      return cached.request;
    }

    const entry: CacheEntry = {
      request: this.receiptImageService.getReceiptImageById(fileId).pipe(
        tap((view) => (entry.value = view)),
        catchError(() => {
          if (this.entries.get(fileId) === entry) {
            this.entries.delete(fileId);
          }
          return of(null);
        }),
        // Not refCounted: stepping away mid-request lets it finish and land in
        // the cache, so stepping back shows it at once.
        shareReplay({ bufferSize: 1, refCount: false })
      ),
    };

    this.entries.set(fileId, entry);
    this.evictOverflow();

    return entry.request;
  }

  /** The entry, moved to the most recently used end; the one place recency is kept. */
  private touch(fileId: number): CacheEntry | undefined {
    const entry = this.entries.get(fileId);
    if (entry) {
      this.entries.delete(fileId);
      this.entries.set(fileId, entry);
    }
    return entry;
  }

  private evictOverflow(): void {
    while (this.entries.size > PREVIEW_IMAGE_CACHE_SIZE) {
      const oldest = this.entries.keys().next().value as number;
      this.entries.delete(oldest);
    }
  }
}
