package handlers

import (
	"encoding/json"
	"errors"
	"net/http"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/services"
	"receipt-wrangler/api/internal/stacktrace"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
)

// checkReceiptCustomFieldFilters authorizes and validates a receipt filter's
// custom field conditions (services.ValidateReceiptCustomFieldFilters) and
// answers a refusal itself: 403 without app.custom-fields.read, 400 with the
// validation errors. ok is false when it wrote a response. An infrastructure
// error is returned for the caller to wrap with its stack.
//
// Every handler that accepts the shared receipt filter calls it inside its
// HandlerFunction, after HandleRequest has checked the caller may read the
// group at all. The two stored-template report routes do not: their caller
// wrote none of the conditions, and the SQL builder fails closed on its own.
func checkReceiptCustomFieldFilters(
	w http.ResponseWriter,
	userId uint,
	filter commands.ReceiptPagedRequestFilter,
) (bool, error) {
	vErr, err := services.ValidateReceiptCustomFieldFilters(userId, filter)
	if errors.Is(err, services.ErrCustomFieldFilterForbidden) {
		utils.WriteCustomErrorResponse(
			w,
			"You do not have permission to filter by custom fields",
			http.StatusForbidden,
		)
		return false, nil
	}
	if err != nil {
		return false, err
	}

	if len(vErr.Errors) > 0 {
		structs.WriteValidatorErrorResponse(w, vErr, http.StatusBadRequest)
		return false, nil
	}

	return true, nil
}

// isMalformedJsonError reports whether err is the request body failing to
// decode into its command - not JSON at all, or a value of the wrong type such
// as a negative or string customFieldId. That is the client's mistake (400),
// unlike failing to read the body (500).
func isMalformedJsonError(err error) bool {
	var syntaxErr *json.SyntaxError
	var typeErr *json.UnmarshalTypeError
	return errors.As(err, &syntaxErr) || errors.As(err, &typeErr)
}

// receiptFilterLoadError answers a failed LoadDataFromRequest on a route that
// carries the receipt filter, as a HandlerFunction return.
func receiptFilterLoadError(w http.ResponseWriter, err error) (int, error) {
	if isMalformedJsonError(err) {
		utils.WriteCustomErrorResponse(w, "Malformed request body", http.StatusBadRequest)
		return 0, nil
	}
	return http.StatusInternalServerError, stacktrace.WithStack(err)
}
