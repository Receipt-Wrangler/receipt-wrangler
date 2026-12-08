package models

import (
	"database/sql/driver"
	"errors"
)

type OcrEngine string

// Tesseract is the only OCR engine. EasyOCR ("easyOcr" / "EASY_OCR") was removed; the
// "migrate-easy-ocr-to-tesseract" data migration moved every stored value onto TESSERACT_NEW.
const (
	TESSERACT     OcrEngine = "tesseract"
	TESSERACT_NEW OcrEngine = "TESSERACT"
)

func (ocrEngine *OcrEngine) Scan(value string) error {
	*ocrEngine = OcrEngine(value)
	return nil
}

func (ocrEngine OcrEngine) IsValid() bool {
	return ocrEngine == TESSERACT || ocrEngine == TESSERACT_NEW
}

func (ocrEngine OcrEngine) Value() (driver.Value, error) {
	if len(ocrEngine) == 0 {
		return "", nil
	}

	if !ocrEngine.IsValid() {
		return nil, errors.New("invalid ocr type")
	}
	return string(ocrEngine), nil
}
