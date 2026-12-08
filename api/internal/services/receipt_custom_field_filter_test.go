package services

import (
	"errors"
	"fmt"
	"testing"

	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
)

type customFieldFilterServiceFixture struct {
	text, selectField models.CustomField
	optionId          uint
}

// seedCustomFieldFilterUser creates a user holding exactly perms at app scope.
func seedCustomFieldFilterUser(t *testing.T, perms []string) uint {
	t.Helper()
	user := models.User{Username: "cf-filter-user", Password: "x"}
	if err := repositories.GetDB().Create(&user).Error; err != nil {
		t.Fatal(err)
	}
	grantUserAppPermissions(t, user.ID, perms)
	return user.ID
}

func seedCustomFieldFilterFields(t *testing.T) customFieldFilterServiceFixture {
	t.Helper()
	db := repositories.GetDB()
	fixture := customFieldFilterServiceFixture{
		text:        models.CustomField{Name: "Note", Type: models.TEXT},
		selectField: models.CustomField{Name: "Kind", Type: models.SELECT, Options: []models.CustomFieldOption{{Value: "A"}}},
	}
	if err := db.Create(&fixture.text).Error; err != nil {
		t.Fatal(err)
	}
	if err := db.Create(&fixture.selectField).Error; err != nil {
		t.Fatal(err)
	}
	fixture.optionId = fixture.selectField.Options[0].ID
	return fixture
}

func customFieldFilterOf(conditions ...commands.ReceiptCustomFieldFilter) commands.ReceiptPagedRequestFilter {
	return commands.ReceiptPagedRequestFilter{CustomFields: conditions}
}

func TestValidateReceiptCustomFieldFilters_NoConditionsNeedsNoPermission(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId := seedCustomFieldFilterUser(t, []string{permissions.AppAccountRead})

	for _, filter := range []commands.ReceiptPagedRequestFilter{
		{},
		{CustomFields: []commands.ReceiptCustomFieldFilter{}},
	} {
		vErr, err := ValidateReceiptCustomFieldFilters(userId, filter)
		if err != nil || len(vErr.Errors) != 0 {
			t.Errorf("got %v / %v, want no error", vErr.Errors, err)
		}
	}
}

// The permission is checked before anything else, so a caller without it is
// refused the same way whether the condition is valid, invalid or names a field
// that does not exist.
func TestValidateReceiptCustomFieldFilters_PermissionComesFirst(t *testing.T) {
	defer repositories.TruncateTestDb()
	fixture := seedCustomFieldFilterFields(t)
	userId := seedCustomFieldFilterUser(t, []string{permissions.AppAccountRead})

	tooMany := make([]commands.ReceiptCustomFieldFilter, MaxReceiptCustomFieldFilters+1)
	for _, conditions := range [][]commands.ReceiptCustomFieldFilter{
		{{CustomFieldId: fixture.text.ID, Operation: commands.EQUALS, Value: "a"}},
		{{CustomFieldId: fixture.text.ID, Operation: commands.BETWEEN, Value: 5}},
		{{CustomFieldId: 999999, Operation: "NOPE"}},
		{{CustomFieldId: 0}},
		tooMany,
	} {
		vErr, err := ValidateReceiptCustomFieldFilters(userId, customFieldFilterOf(conditions...))
		if !errors.Is(err, ErrCustomFieldFilterForbidden) {
			t.Errorf("%d conditions: got %v, want ErrCustomFieldFilterForbidden", len(conditions), err)
		}
		if len(vErr.Errors) != 0 {
			t.Errorf("leaked validation errors to an unauthorized caller: %v", vErr.Errors)
		}
	}
}

func TestValidateReceiptCustomFieldFilters_ValidConditions(t *testing.T) {
	defer repositories.TruncateTestDb()
	fixture := seedCustomFieldFilterFields(t)
	userId := seedCustomFieldFilterUser(t, []string{permissions.AppCustomFieldsRead})

	vErr, err := ValidateReceiptCustomFieldFilters(userId, customFieldFilterOf(
		commands.ReceiptCustomFieldFilter{CustomFieldId: fixture.text.ID, Operation: commands.CONTAINS, Value: "a"},
		commands.ReceiptCustomFieldFilter{
			CustomFieldId: fixture.selectField.ID, Operation: commands.CONTAINS, Value: []interface{}{float64(fixture.optionId)},
		},
		// A deleted field is not an error: it matches nothing.
		commands.ReceiptCustomFieldFilter{CustomFieldId: 999999, Operation: commands.EQUALS, Value: "x"},
	))
	if err != nil || len(vErr.Errors) != 0 {
		t.Fatalf("got %v / %v, want no error", vErr.Errors, err)
	}
}

func TestValidateReceiptCustomFieldFilters_ErrorKeys(t *testing.T) {
	defer repositories.TruncateTestDb()
	fixture := seedCustomFieldFilterFields(t)
	userId := seedCustomFieldFilterUser(t, []string{permissions.AppCustomFieldsRead})

	valid := commands.ReceiptCustomFieldFilter{CustomFieldId: fixture.text.ID, Operation: commands.EQUALS, Value: "a"}
	cases := []struct {
		name       string
		conditions []commands.ReceiptCustomFieldFilter
		wantKeys   []string
	}{
		{
			name:       "missing field id",
			conditions: []commands.ReceiptCustomFieldFilter{valid, {Operation: commands.EQUALS, Value: "a"}},
			wantKeys:   []string{"filter.customFields.1.customFieldId"},
		},
		{
			name:       "a field named twice",
			conditions: []commands.ReceiptCustomFieldFilter{valid, valid},
			wantKeys:   []string{"filter.customFields.1.customFieldId"},
		},
		{
			name:       "empty operation",
			conditions: []commands.ReceiptCustomFieldFilter{{CustomFieldId: fixture.text.ID, Value: "a"}},
			wantKeys:   []string{"filter.customFields.0.operation"},
		},
		{
			name:       "unknown operation",
			conditions: []commands.ReceiptCustomFieldFilter{{CustomFieldId: fixture.text.ID, Operation: "LIKE", Value: "a"}},
			wantKeys:   []string{"filter.customFields.0.operation"},
		},
		{
			name:       "operation the type does not support",
			conditions: []commands.ReceiptCustomFieldFilter{{CustomFieldId: fixture.text.ID, Operation: commands.GREATER_THAN, Value: "a"}},
			wantKeys:   []string{"filter.customFields.0.operation"},
		},
		{
			name: "unknown operation on a deleted field",
			conditions: []commands.ReceiptCustomFieldFilter{
				valid, {CustomFieldId: 999999, Operation: "DROP"},
			},
			wantKeys: []string{"filter.customFields.1.operation"},
		},
		{
			name:       "bad value",
			conditions: []commands.ReceiptCustomFieldFilter{{CustomFieldId: fixture.text.ID, Operation: commands.EQUALS, Value: true}},
			wantKeys:   []string{"filter.customFields.0.value"},
		},
		{
			name: "another field's option",
			conditions: []commands.ReceiptCustomFieldFilter{{
				CustomFieldId: fixture.selectField.ID, Operation: commands.CONTAINS, Value: []interface{}{float64(fixture.optionId + 100)},
			}},
			wantKeys: []string{"filter.customFields.0.value"},
		},
		{
			name: "every bad entry is reported",
			conditions: []commands.ReceiptCustomFieldFilter{
				{CustomFieldId: fixture.text.ID, Operation: commands.EQUALS, Value: 1.0},
				{CustomFieldId: fixture.selectField.ID, Operation: commands.EQUALS},
			},
			wantKeys: []string{"filter.customFields.0.value", "filter.customFields.1.operation"},
		},
	}

	for _, testCase := range cases {
		t.Run(testCase.name, func(t *testing.T) {
			vErr, err := ValidateReceiptCustomFieldFilters(userId, customFieldFilterOf(testCase.conditions...))
			if err != nil {
				t.Fatal(err)
			}
			if len(vErr.Errors) != len(testCase.wantKeys) {
				t.Fatalf("errors = %v, want keys %v", vErr.Errors, testCase.wantKeys)
			}
			for _, key := range testCase.wantKeys {
				if vErr.Errors[key] == "" {
					t.Errorf("missing error %q in %v", key, vErr.Errors)
				}
			}
		})
	}
}

func TestValidateReceiptCustomFieldFilters_Cap(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId := seedCustomFieldFilterUser(t, []string{permissions.AppCustomFieldsRead})

	conditions := func(count int) []commands.ReceiptCustomFieldFilter {
		list := make([]commands.ReceiptCustomFieldFilter, count)
		for i := range list {
			// Distinct deleted fields: valid, and match nothing.
			list[i] = commands.ReceiptCustomFieldFilter{CustomFieldId: uint(100000 + i), Operation: commands.EQUALS, Value: "x"}
		}
		return list
	}

	vErr, err := ValidateReceiptCustomFieldFilters(userId, customFieldFilterOf(conditions(MaxReceiptCustomFieldFilters)...))
	if err != nil || len(vErr.Errors) != 0 {
		t.Fatalf("at the cap: got %v / %v", vErr.Errors, err)
	}

	vErr, err = ValidateReceiptCustomFieldFilters(userId, customFieldFilterOf(conditions(MaxReceiptCustomFieldFilters+1)...))
	if err != nil {
		t.Fatal(err)
	}
	if vErr.Errors["filter.customFields"] == "" || len(vErr.Errors) != 1 {
		t.Fatalf("over the cap: got %v", vErr.Errors)
	}
	if want := fmt.Sprintf("At most %d custom fields may be filtered on", MaxReceiptCustomFieldFilters); vErr.Errors["filter.customFields"] != want {
		t.Errorf("message = %q, want %q", vErr.Errors["filter.customFields"], want)
	}
}
