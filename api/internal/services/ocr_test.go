package services

import (
	"path/filepath"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/repositories"
	"strings"
	"testing"
)

// Tesseract is the only OCR engine, so ReadImage must run it whatever ocrEngine a
// setting holds. A setting still on the removed EasyOCR used to match no branch and
// come back with empty text and no error.
func TestReadImageRunsTesseractWhateverTheStoredEngine(t *testing.T) {
	defer repositories.TruncateTestDb()

	imagePath := filepath.Join(testApiRoot(), "testing", "ocr-text.png")
	tesseract := models.TESSERACT_NEW
	legacyTesseract := models.TESSERACT
	easyOcr := models.OcrEngine("EASY_OCR")
	legacyEasyOcr := models.OcrEngine("easyOcr")

	engines := map[string]*models.OcrEngine{
		"TESSERACT":          &tesseract,
		"legacy tesseract":   &legacyTesseract,
		"removed EASY_OCR":   &easyOcr,
		"removed easyOcr":    &legacyEasyOcr,
		"no engine recorded": nil,
	}

	for name, engine := range engines {
		t.Run(name, func(t *testing.T) {
			service := NewOcrService(nil, models.ReceiptProcessingSettings{OcrEngine: engine})

			text, systemTask, err := service.ReadImage(imagePath)
			if err != nil {
				t.Fatalf("ReadImage returned an error: %v", err)
			}
			if systemTask.Status != models.SYSTEM_TASK_SUCCEEDED {
				t.Errorf("expected status %s, got %s", models.SYSTEM_TASK_SUCCEEDED, systemTask.Status)
			}
			if !strings.Contains(strings.ToUpper(text), "TOTAL") {
				t.Errorf("expected the OCR text to contain TOTAL, got %q", text)
			}
		})
	}
}
