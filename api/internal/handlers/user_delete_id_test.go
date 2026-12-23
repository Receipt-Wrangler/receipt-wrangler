package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/testdb"
	"slices"
	"strings"
	"testing"

	jwtmiddleware "github.com/auth0/go-jwt-middleware/v2"
	"github.com/auth0/go-jwt-middleware/v2/validator"
	"github.com/go-chi/chi/v5"
)

// deleteUserAs deletes the user named by id, through the single or the bulk
// endpoint, with callerId signed in.
func deleteUserAs(t *testing.T, callerId uint, id string, bulk bool) *httptest.ResponseRecorder {
	t.Helper()
	handler, body := DeleteUser, ""
	if bulk {
		bytes, err := json.Marshal(commands.BulkUserDeleteCommand{UserIds: []string{id}})
		if err != nil {
			t.Fatal(err)
		}
		handler, body = BulkDeleteUsers, string(bytes)
	}

	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodDelete, "/api", strings.NewReader(body))
	chiContext := chi.NewRouteContext()
	chiContext.URLParams.Add("id", id)
	ctx := context.WithValue(r.Context(), chi.RouteCtxKey, chiContext)
	ctx = context.WithValue(ctx, jwtmiddleware.ContextKey{}, &validator.ValidatedClaims{
		CustomClaims: &structs.Claims{UserId: callerId},
	})

	handler(w, r.WithContext(ctx))
	return w
}

// StringToUint accepts "01" and " 1" as 1. A user id compared as text would let
// someone delete their own account past the check that forbids it, and any
// accepted spelling must delete that user and nobody else.
func TestDeleteUserComparesIdsAsNumbers(t *testing.T) {
	tests := map[string]struct {
		format     string
		self       bool
		wantDelete bool
		wantStatus int // for the single delete
		wantBulk   int
	}{
		"own id":                     {"%d", true, false, http.StatusInternalServerError, http.StatusBadRequest},
		"own id, zero padded":        {"0%d", true, false, http.StatusInternalServerError, http.StatusBadRequest},
		"own id, leading space":      {" %d", true, false, http.StatusInternalServerError, http.StatusBadRequest},
		"own id, trailing space":     {"%d ", true, false, http.StatusInternalServerError, http.StatusBadRequest},
		"not a number":               {"id = %d", false, false, http.StatusBadRequest, http.StatusBadRequest},
		"other user":                 {"%d", false, true, http.StatusOK, http.StatusOK},
		"other user, zero padded":    {"0%d", false, true, http.StatusOK, http.StatusOK},
		"other user, leading space":  {" %d", false, true, http.StatusOK, http.StatusOK},
		"other user, trailing space": {"%d ", false, true, http.StatusOK, http.StatusOK},
	}

	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		for name, test := range tests {
			for _, bulk := range []bool{false, true} {
				t.Run(fmt.Sprintf("%s/bulk=%v", name, bulk), func(t *testing.T) {
					defer repositories.TruncateTestDb()
					db := repositories.GetDB()
					if test.wantDelete && db.Dialector.Name() == "mysql" {
						t.Skip("deleting a user nests transactions, and the emulated MySQL has no savepoints")
					}
					users := make([]models.User, 3)
					for i := range users {
						users[i] = models.User{Username: fmt.Sprint("user", i), Password: "x", DisplayName: "u"}
						if err := db.Create(&users[i]).Error; err != nil {
							t.Fatal(err)
						}
						if err := db.Create(&models.UserPrefernces{UserId: users[i].ID}).Error; err != nil {
							t.Fatal(err)
						}
					}
					caller, otherAdmin, target := users[0].ID, users[1].ID, users[2].ID
					// Two administrators, so the last-admin check is not what refuses.
					grantAllAppPerms(t, caller)
					grantAllAppPerms(t, otherAdmin)
					wantRemaining := []uint{caller, otherAdmin, target}
					if test.wantDelete {
						wantRemaining = []uint{caller, otherAdmin}
					}
					if test.self {
						target = caller
					}

					wantStatus := test.wantStatus
					if bulk {
						wantStatus = test.wantBulk
					}
					w := deleteUserAs(t, caller, fmt.Sprintf(test.format, target), bulk)
					if w.Code != wantStatus {
						t.Errorf("status = %d, want %d; body %s", w.Code, wantStatus, w.Body.String())
					}

					var remaining []uint
					if err := db.Model(&models.User{}).Order("id").Pluck("id", &remaining).Error; err != nil {
						t.Fatal(err)
					}
					if !slices.Equal(remaining, wantRemaining) {
						t.Errorf("users left = %v, want %v", remaining, wantRemaining)
					}
				})
			}
		}
	})
}
