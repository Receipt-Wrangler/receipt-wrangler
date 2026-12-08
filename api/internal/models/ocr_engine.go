package models

import (
	"database/sql/driver"
	"errors"
)

type OcrEngine string

// Tesseract is the only OCR engine. EasyOCR ("easyOcr" / "EASY_OCR") was removed. The legacy
// lowercase TESSERACT is still accepted on input but never stored: writes go through Canonical(),
// and the "migrate-easy-ocr-to-tesseract" data migration moved every stored value onto TESSERACT_NEW.
const (
	TESSERACT     OcrEngine = "tesseract"
	TESSERACT_NEW OcrEngine = "TESSERACT"
)

func (ocrEngine *OcrEngine) Scan(value string) error {
	*ocrEngine = OcrEngine(value)
	return nil
}

// Canonical is the value to store: the legacy lowercase TESSERACT becomes TESSERACT_NEW, the one
// value the API documents, so a client never reads back a value outside its enum. Every other
// value, empty included, is returned unchanged.
func (ocrEngine OcrEngine) Canonical() OcrEngine {
	if ocrEngine == TESSERACT {
		return TESSERACT_NEW
	}
	return ocrEngine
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
