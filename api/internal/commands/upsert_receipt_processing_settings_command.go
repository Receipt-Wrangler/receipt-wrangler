package commands

import (
	"encoding/json"
	"net/http"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
)

type UpsertReceiptProcessingSettingsCommand struct {
	Name          string              `json:"name"`
	Description   string              `json:"description"`
	AiType        models.AiClientType `json:"aiType"`
	Url           string              `json:"url"`
	Key           string              `json:"key"`
	Model         string              `json:"model"`
	IsVisionModel             bool                `json:"isVisionModel"`
	EnforceJsonResponseFormat bool                `json:"enforceJsonResponseFormat"`
	OcrEngine                 models.OcrEngine    `json:"ocrEngine"`
	PromptId      uint                `json:"promptId"`
}

func (command *UpsertReceiptProcessingSettingsCommand) LoadDataFromRequest(w http.ResponseWriter, r *http.Request) error {
	bytes, err := utils.GetBodyData(w, r)
	if err != nil {
		return err
	}

	err = json.Unmarshal(bytes, &command)
	if err != nil {
		return err
	}

	return nil
}

func (command *UpsertReceiptProcessingSettingsCommand) Validate(updateKey bool) structs.ValidatorError {
	vErrs := structs.ValidatorError{}
	errors := map[string]string{}
	vErrs.Errors = errors

	if len(command.Name) == 0 {
		errors["name"] = "name is required"
		return vErrs
	}

	if !command.IsVisionModel && len(command.OcrEngine) == 0 {
		errors["ocrEngine"] = "ocrEngine is required"
		return vErrs
	}

	// Checked here, not left to OcrEngine.Value(): that only runs on the write, where a stale
	// client still sending the removed EASY_OCR would surface as a 500 rather than a 400.
	if len(command.OcrEngine) > 0 && !command.OcrEngine.IsValid() {
		errors["ocrEngine"] = "ocrEngine must be TESSERACT"
	}

	if command.PromptId < 1 {
		errors["promptId"] = "promptId must be greater than 0"
	}

	if len(command.AiType) == 0 {
		errors["type"] = "type is required"
		return vErrs
	}

	if command.AiType == models.OPEN_AI_NEW || command.AiType == models.GEMINI_NEW {
		if command.Key == "" && updateKey {
			errors["key"] = "key is required"
		}

		if command.Url != "" {
			errors["url"] = "url is not required"
		}
	}

	if command.AiType == models.OPEN_AI_CUSTOM_NEW || command.AiType == models.OLLAMA {
		if len(command.Url) == 0 {
			errors["url"] = "url is required"
		}
	}

	return vErrs
}

func (command *UpsertReceiptProcessingSettingsCommand) IsEmpty() bool {
	return command.Name == "" &&
		command.Description == "" &&
		command.AiType == "" &&
		command.Url == "" &&
		command.Key == "" &&
		command.Model == "" &&
		command.IsVisionModel == false &&
		command.EnforceJsonResponseFormat == false &&
		command.OcrEngine == "" &&
		command.PromptId == 0
}
