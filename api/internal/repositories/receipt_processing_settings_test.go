package repositories

import (
	"database/sql"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/testdb"
	"receipt-wrangler/api/internal/utils"
	"strconv"
	"testing"
)

func createOcrEngineTestPrompt(t *testing.T) models.Prompt {
	t.Helper()
	prompt := models.Prompt{Name: "ocr-engine-prompt", Prompt: "Receipt: @ocrText"}
	if err := GetDB().Create(&prompt).Error; err != nil {
		t.Fatalf("creating prompt: %v", err)
	}
	return prompt
}

func storedOcrEngine(t *testing.T, id uint) sql.NullString {
	t.Helper()
	var stored sql.NullString
	if err := GetDB().Raw("SELECT ocr_engine FROM receipt_processing_settings WHERE id = ?", id).
		Scan(&stored).Error; err != nil {
		t.Fatalf("reading ocr_engine: %v", err)
	}
	return stored
}

// The legacy lowercase "tesseract" is still accepted on input, but it is stored, and
// returned, as "TESSERACT": the API documents only that value, and the desktop shows the
// engine through an options list with no entry for the lowercase one.
func TestCreateReceiptProcessingSettingsStoresCanonicalOcrEngine(t *testing.T) {
	defer TruncateTestDb()
	prompt := createOcrEngineTestPrompt(t)
	repository := NewReceiptProcessingSettings(nil)

	settings, err := repository.CreateReceiptProcessingSettings(commands.UpsertReceiptProcessingSettingsCommand{
		Name:      "legacy",
		AiType:    models.OLLAMA,
		Url:       "http://localhost:11434",
		OcrEngine: models.TESSERACT,
		PromptId:  prompt.ID,
	})
	if err != nil {
		t.Fatalf("CreateReceiptProcessingSettings returned an error: %v", err)
	}

	if settings.OcrEngine == nil || *settings.OcrEngine != models.TESSERACT_NEW {
		utils.PrintTestError(t, settings.OcrEngine, models.TESSERACT_NEW)
	}
	if stored := storedOcrEngine(t, settings.ID); stored.String != string(models.TESSERACT_NEW) {
		utils.PrintTestError(t, stored.String, models.TESSERACT_NEW)
	}
}

func TestUpdateReceiptProcessingSettingsStoresCanonicalOcrEngine(t *testing.T) {
	defer TruncateTestDb()
	prompt := createOcrEngineTestPrompt(t)
	repository := NewReceiptProcessingSettings(nil)

	command := commands.UpsertReceiptProcessingSettingsCommand{
		Name:      "settings",
		AiType:    models.OLLAMA,
		Url:       "http://localhost:11434",
		OcrEngine: models.TESSERACT_NEW,
		PromptId:  prompt.ID,
	}
	created, err := repository.CreateReceiptProcessingSettings(command)
	if err != nil {
		t.Fatalf("CreateReceiptProcessingSettings returned an error: %v", err)
	}

	command.OcrEngine = models.TESSERACT
	updated, err := repository.UpdateReceiptProcessingSettingsById(strconv.FormatUint(uint64(created.ID), 10), false, command)
	if err != nil {
		t.Fatalf("UpdateReceiptProcessingSettingsById returned an error: %v", err)
	}

	if updated.OcrEngine == nil || *updated.OcrEngine != models.TESSERACT_NEW {
		utils.PrintTestError(t, updated.OcrEngine, models.TESSERACT_NEW)
	}
	if stored := storedOcrEngine(t, created.ID); stored.String != string(models.TESSERACT_NEW) {
		utils.PrintTestError(t, stored.String, models.TESSERACT_NEW)
	}
}

// A vision-model setting has no OCR engine, and canonicalizing must not give it one.
func TestCreateReceiptProcessingSettingsLeavesVisionEngineEmpty(t *testing.T) {
	defer TruncateTestDb()
	prompt := createOcrEngineTestPrompt(t)
	repository := NewReceiptProcessingSettings(nil)

	settings, err := repository.CreateReceiptProcessingSettings(commands.UpsertReceiptProcessingSettingsCommand{
		Name:          "vision",
		AiType:        models.OLLAMA,
		Url:           "http://localhost:11434",
		IsVisionModel: true,
		PromptId:      prompt.ID,
	})
	if err != nil {
		t.Fatalf("CreateReceiptProcessingSettings returned an error: %v", err)
	}

	if stored := storedOcrEngine(t, settings.ID); stored.Valid && stored.String != "" {
		utils.PrintTestError(t, stored.String, "no engine")
	}
}

// The id is a string, and GORM reads a string that is not a number as a SQL
// condition unless it is bound.
func TestGetReceiptProcessingSettingsByIdBindsTheId(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer TruncateTestDb()
		prompt := createOcrEngineTestPrompt(t)
		created := models.ReceiptProcessingSettings{Name: "settings", PromptId: prompt.ID}
		if err := GetDB().Create(&created).Error; err != nil {
			t.Fatalf("creating settings: %v", err)
		}
		repository := NewReceiptProcessingSettings(nil)

		found, err := repository.GetReceiptProcessingSettingsById(utils.UintToString(created.ID))
		if err != nil {
			t.Fatalf("GetReceiptProcessingSettingsById returned an error: %v", err)
		}
		if found.ID != created.ID {
			utils.PrintTestError(t, found.ID, created.ID)
		}

		found, err = repository.GetReceiptProcessingSettingsById("id > 0")
		if err == nil {
			t.Errorf("a condition passed as the id returned settings %d, expected an error", found.ID)
		}
	})
}
