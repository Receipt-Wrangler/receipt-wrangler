package models

import (
	"receipt-wrangler/api/internal/utils"
	"testing"
)

func TestOcrEngine_Value(t *testing.T) {
	valid := []OcrEngine{TESSERACT, TESSERACT_NEW}
	for _, v := range valid {
		assertValuerValid(t, string(v), v, string(v))
	}

	// An empty value is accepted and normalized to "".
	assertValuerValid(t, "empty", OcrEngine(""), "")
}

func TestOcrEngine_Value_Invalid(t *testing.T) {
	assertValuerInvalid(t, "bogus", OcrEngine("bogus"))
	// EasyOCR was removed; both its spellings are now rejected.
	assertValuerInvalid(t, "easyOcr", OcrEngine("easyOcr"))
	assertValuerInvalid(t, "EASY_OCR", OcrEngine("EASY_OCR"))
}

func TestOcrEngine_Scan(t *testing.T) {
	var engine OcrEngine
	err := engine.Scan("tesseract")
	if err != nil {
		utils.PrintTestError(t, err, nil)
	}
	if engine != TESSERACT {
		utils.PrintTestError(t, engine, TESSERACT)
	}
}
