package handlers

import (
	"net/http"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/constants"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/services"
	"receipt-wrangler/api/internal/stacktrace"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"

	"github.com/go-chi/chi/v5"
)

func GetPieChartData(w http.ResponseWriter, r *http.Request) {
	groupId := chi.URLParam(r, "groupId")

	handler := structs.Handler{
		ErrorMessage:     "Error getting pie chart data",
		Writer:           w,
		Request:          r,
		GroupId:          groupId,
		GroupPermissions: []string{permissions.GroupWidgetsRead},
		ResponseType:     constants.ApplicationJson,
		HandlerFunction: func(w http.ResponseWriter, r *http.Request) (int, error) {
			command := commands.PieChartDataCommand{}
			err := command.LoadDataFromRequest(w, r)
			if err != nil {
				return receiptFilterLoadError(w, err)
			}

			vErr := command.Validate()
			if len(vErr.Errors) > 0 {
				structs.WriteValidatorErrorResponse(w, vErr, http.StatusBadRequest)
				return 0, nil
			}

			token := structs.GetClaims(r)

			ok, err := checkReceiptCustomFieldFilters(w, token.UserId, command.Filter)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}
			if !ok {
				return 0, nil
			}

			pieChartService := services.NewPieChartService(nil)

			pieChartData, err := pieChartService.GetPieChartData(token.UserId, groupId, command)
			if err != nil {
				return http.StatusInternalServerError, stacktrace.WithStack(err)
			}

			bytes, err := utils.MarshalResponseData(pieChartData)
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
