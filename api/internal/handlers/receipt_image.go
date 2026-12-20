package handlers

import (
	"errors"
	"net/http"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/constants"
	"receipt-wrangler/api/internal/logging"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/services"
	"receipt-wrangler/api/internal/stacktrace"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
	"time"

	"github.com/go-chi/chi/v5"
)

func UploadReceiptImage(w http.ResponseWriter, r *http.Request) {
	errMessage := "Error uploading image."
	fileRepository := repositories.NewFileRepository(nil)

	err := r.ParseMultipartForm(constants.MultipartFormMaxSize)
	if err != nil {
		logging.LogStd(logging.LOG_LEVEL_ERROR, err.Error())
		utils.WriteCustomErrorResponse(w, errMessage, http.StatusInternalServerError)
	}

	receiptId, err := utils.StringToUint(r.Form.Get("receiptId"))
	if err != nil {
		logging.LogStd(logging.LOG_LEVEL_ERROR, err.Error())
		utils.WriteCustomErrorResponse(w, errMessage, http.StatusInternalServerError)
	}

	file, fileHeader, err := r.FormFile("file")
	if err != nil {
		logging.LogStd(logging.LOG_LEVEL_ERROR, err.Error())
		utils.WriteCustomErrorResponse(w, errMessage, http.StatusInternalServerError)
	}
	defer file.Close()

	// TODO: Validate size
	handler := structs.Handler{
		ErrorMessage:     errMessage,
		Writer:           w,
		Request:          r,
		ResponseType:     constants.ApplicationJson,
		ReceiptId:        r.Form.Get("receiptId"),
		GroupPermissions: []string{permissions.GroupReceiptsUpdate},
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			fileBytes := make([]byte, fileHeader.Size)

			_, err = file.Read(fileBytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			_, err = fileRepository.ValidateFileType(fileBytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileImageRepository := repositories.NewReceiptImageRepository(nil)
			fileData := models.FileData{
				Name:      fileHeader.Filename,
				Size:      uint(fileHeader.Size),
				ReceiptId: receiptId,
			}

			token := structs.GetClaims(r)
			var createdFile models.FileData
			err = repositories.NewReceiptChangeRecorder(token.UserId, receiptId).Record(func() error {
				var createErr error
				createdFile, createErr = fileImageRepository.CreateReceiptImage(fileData, fileBytes)
				return createErr
			})
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileBytes, err = fileRepository.GetBytesForFileData(createdFile)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			encodedImage, err := fileRepository.BuildEncodedImageString(fileBytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileDataView := models.FileDataView{}.FromFileData(createdFile)
			fileDataView.EncodedImage = encodedImage

			bytes, err := utils.MarshalResponseData(fileDataView)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.WriteHeader(200)
			w.Write(bytes)

			return 0, nil
		},
	}
	HandleRequest(handler)
}

func GetReceiptImage(w http.ResponseWriter, r *http.Request) {
	db := repositories.GetDB()
	errorMessage := "Error retrieving image."
	var fileData models.FileData
	id := chi.URLParam(r, "id")

	err := db.Model(models.FileData{}).Where("id = ?", id).First(&fileData).Error
	if err != nil {
		utils.WriteCustomErrorResponse(w, errorMessage, http.StatusInternalServerError)
		return
	}
	stringReceiptId := utils.UintToString(fileData.ReceiptId)

	handler := structs.Handler{
		ErrorMessage:     "Error retrieving image.",
		ReceiptId:        stringReceiptId,
		GroupPermissions: []string{permissions.GroupReceiptsRead},
		Writer:           w,
		Request:          r,
		ResponseType:     constants.ApplicationJson,
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			var receipt models.Receipt
			var bytes []byte
			result := models.FileDataView{}

			err = db.Model(models.Receipt{}).Where("id = ?", fileData.ReceiptId).Select("id").Find(&receipt).Error
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileRepository := repositories.NewFileRepository(nil)
			bytes, err = fileRepository.GetBytesForFileData(fileData)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			imageData, err := fileRepository.BuildEncodedImageString(bytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			result = models.FileDataView{}.FromFileData(fileData)
			result.EncodedImage = imageData

			resultBytes, err := utils.MarshalResponseData(result)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.WriteHeader(http.StatusOK)
			w.Write(resultBytes)

			return 0, nil
		},
	}

	HandleRequest(handler)
}

func DownloadReceiptImage(w http.ResponseWriter, r *http.Request) {
	db := repositories.GetDB()
	errorMessage := "Error retrieving image."
	var fileData models.FileData
	id := chi.URLParam(r, "id")

	err := db.Model(models.FileData{}).Where("id = ?", id).First(&fileData).Error
	if err != nil {
		utils.WriteCustomErrorResponse(w, errorMessage, http.StatusInternalServerError)
		return
	}
	stringReceiptId := utils.UintToString(fileData.ReceiptId)

	handler := structs.Handler{
		ErrorMessage:     "Error downloading image.",
		ReceiptId:        stringReceiptId,
		GroupPermissions: []string{permissions.GroupReceiptsRead},
		Writer:           w,
		Request:          r,
		ResponseType:     "",
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			fileRepository := repositories.NewFileRepository(nil)

			path, err := fileRepository.BuildFilePath(utils.UintToString(fileData.ReceiptId), utils.UintToString(fileData.ID), fileData.Name)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.Header().Set("Content-Disposition", "attachment; filename="+fileData.Name)

			http.ServeFile(w, r, path)

			return 0, nil
		},
	}

	HandleRequest(handler)
}

func RemoveReceiptImage(w http.ResponseWriter, r *http.Request) {
	db := repositories.GetDB()
	errorMessage := "Error deleting image."

	id := chi.URLParam(r, "id")
	var fileData models.FileData

	err := db.Model(models.FileData{}).Where("id = ?", id).First(&fileData).Error
	if err != nil {
		utils.WriteCustomErrorResponse(w, errorMessage, http.StatusInternalServerError)
	}
	stringReceiptId := utils.UintToString(fileData.ReceiptId)

	handler := structs.Handler{
		ErrorMessage:     "Error deleting image.",
		ReceiptId:        stringReceiptId,
		GroupPermissions: []string{permissions.GroupReceiptsUpdate},
		Writer:           w,
		Request:          r,
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			token := structs.GetClaims(r)
			allowed, err := enforceImageDeleteKeepsRequired(w, token.UserId, fileData.ReceiptId, fileData.ID)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}
			if !allowed {
				return 0, nil
			}

			// The row is what the receipt's history records; the file goes once
			// the row is gone.
			err = repositories.NewReceiptChangeRecorder(token.UserId, fileData.ReceiptId).Record(func() error {
				return db.Delete(fileData).Error
			})
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileRepository := repositories.NewFileRepository(nil)
			path, err := fileRepository.BuildFilePath(utils.UintToString(fileData.ReceiptId), id, fileData.Name)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			err = utils.RemoveDataPath(path)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.WriteHeader(http.StatusOK)
			return 0, nil
		},
	}

	HandleRequest(handler)
}

func MagicFillFromImage(w http.ResponseWriter, r *http.Request) {
	handler := structs.Handler{
		ErrorMessage: "Error performing magic fill.",
		Writer:       w,
		Request:      r,
		ResponseType: constants.ApplicationJson,
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			receiptImageId := r.URL.Query().Get("receiptImageId")
			receiptCommand := commands.UpsertReceiptCommand{}
			systemTaskService := services.NewSystemTaskService(nil)
			token := structs.GetClaims(r)

			var startTimer time.Time
			var endTimer time.Time

			if len(receiptImageId) > 0 {
				// The response is what the AI read off the receipt, so the caller has to
				// be allowed to read receipts as well as to run magic fill.
				errCode, err := validateReceiptImageAccess(
					r,
					receiptImageId,
					permissions.GroupReceiptsRead,
					permissions.GroupReceiptsMagicFill,
				)
				if err != nil {
					return errCode, stacktrace.WithStack(err)
				}

				startTimer = time.Now()
				command, metadata, err := services.ReadReceiptImage(receiptImageId)
				endTimer = time.Now()

				_, taskErr := systemTaskService.CreateSystemTasksFromMetadata(
					metadata,
					startTimer,
					endTimer,
					models.MAGIC_FILL,
					&token.UserId,
					nil,
					"",
					nil,
				)
				if taskErr != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(taskErr)
				}

				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}

				receiptCommand = command
			} else {
				// An upload belongs to no group yet, so any group of the caller's may
				// grant magic fill.
				hasPermission, err := services.NewPermissionService(nil).HasGroupPermissionsInAnyGroup(token.UserId, permissions.GroupReceiptsMagicFill)
				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}
				if !hasPermission {
					return http.StatusForbidden, stacktrace.WithStack(errors.New("user is unauthorized to perform magic fill"))
				}

				err = r.ParseMultipartForm(constants.MultipartFormMaxSize)
				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}

				file, fileHeader, err := r.FormFile("file")
				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}
				defer file.Close()

				fileBytes := make([]byte, fileHeader.Size)
				_, err = file.Read(fileBytes)
				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}

				magicFillCommand := commands.MagicFillCommand{
					ImageData: fileBytes,
					Filename:  fileHeader.Filename,
				}

				startTimer = time.Now()
				command, metadata, err := services.MagicFillFromImage(magicFillCommand, "", token.UserId)
				endTimer = time.Now()

				_, taskErr := systemTaskService.CreateSystemTasksFromMetadata(
					metadata,
					startTimer,
					endTimer,
					models.MAGIC_FILL,
					&token.UserId,
					nil,
					"",
					nil,
				)
				if taskErr != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(taskErr)
				}

				if err != nil {
					return http.StatusInternalServerError, stacktrace.WithStack(err)
				}

				receiptCommand = command
			}

			bytes, err := utils.MarshalResponseData(receiptCommand)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.WriteHeader(http.StatusOK)
			w.Write(bytes)

			return 0, nil
		},
	}

	HandleRequest(handler)
}

// ConvertToJpg is a stateless image utility: it converts the caller's own
// uploaded bytes to a JPG and returns them without reading or writing any stored
// receipt or group data, so there is no resource to scope a permission against.
// It is intentionally not permission-gated (authentication is still required by
// the router).
func ConvertToJpg(w http.ResponseWriter, r *http.Request) {
	handler := structs.Handler{
		ErrorMessage: "Error converting image.",
		Writer:       w,
		Request:      r,
		ResponseType: constants.ApplicationJson,
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			fileRepository := repositories.NewFileRepository(nil)
			result := make(map[string]string)

			err := r.ParseMultipartForm(50 << 20)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			file, fileHeader, err := r.FormFile("file")
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			fileBytes := make([]byte, fileHeader.Size)
			_, err = file.Read(fileBytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			// The standalone ValidateFileType this replaced was redundant —
			// GetBytesFromImageBytes calls it first and returns the same error.
			encodedString, err := fileRepository.BuildDisplayImageString(fileBytes)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			result["encodedImage"] = encodedString
			bytes, err := utils.MarshalResponseData(result)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			w.WriteHeader(200)
			w.Write(bytes)

			return 0, nil
		},
	}

	HandleRequest(handler)
}

func validateReceiptImageAccess(r *http.Request, receiptImageId string, requiredPermissions ...string) (int, error) {
	token := structs.GetClaims(r)
	permissionService := services.NewPermissionService(nil)

	receiptImageIdUint, err := utils.StringToUint(receiptImageId)
	if err != nil {
		return http.StatusInternalServerError, stacktrace.WithStack(err)
	}
	receiptImageRepository := repositories.NewReceiptImageRepository(nil)

	receiptImage, err := receiptImageRepository.GetReceiptImageById(receiptImageIdUint)
	if err != nil {
		return http.StatusInternalServerError, stacktrace.WithStack(err)
	}

	hasPermission, err := permissionService.HasGroupPermissions(token.UserId, receiptImage.Receipt.GroupId, requiredPermissions...)
	if err != nil {
		return http.StatusInternalServerError, stacktrace.WithStack(err)
	}
	if !hasPermission {
		return http.StatusForbidden, stacktrace.WithStack(errors.New("user is unauthorized to access entity"))
	}

	// This gate runs in the handler rather than through HandleRequest's ReceiptId,
	// so it has to apply the paid-by visibility (and member isolation) check itself.
	// Otherwise a receipt hidden from the caller can be read through its image.
	paidByVisible, err := permissionService.ReceiptPaidByVisible(token.UserId, receiptImage.Receipt.GroupId, receiptImage.Receipt.PaidByUserID)
	if err != nil {
		return http.StatusInternalServerError, stacktrace.WithStack(err)
	}
	if !paidByVisible {
		return http.StatusForbidden, stacktrace.WithStack(errors.New("user is unauthorized to access entity"))
	}

	return 0, nil
}
