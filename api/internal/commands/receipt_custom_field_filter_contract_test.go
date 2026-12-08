package commands

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"gopkg.in/yaml.v3"
)

// The custom field conditions ride inside ReportTemplate.configuration, which
// every mobile build deserializes. The generated Dart client renders an enum as
// a closed EnumClass that throws on a value it does not know, and has no null
// guard, so: the list stays optional, the operation stays a plain string, and
// the value stays untyped.
func TestReceiptCustomFieldFilterContract(t *testing.T) {
	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("runtime.Caller failed")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(thisFile), "..", "..", "swagger.yml"))
	if err != nil {
		t.Fatalf("read swagger.yml: %v", err)
	}

	type property struct {
		Type  interface{}            `yaml:"type"`
		Enum  []string               `yaml:"enum"`
		Ref   string                 `yaml:"$ref"`
		Items map[string]interface{} `yaml:"items"`
	}
	type schema struct {
		Required   []string            `yaml:"required"`
		Properties map[string]property `yaml:"properties"`
	}
	var doc struct {
		Components struct {
			Schemas map[string]schema `yaml:"schemas"`
		} `yaml:"components"`
	}
	if err := yaml.Unmarshal(data, &doc); err != nil {
		t.Fatalf("parse swagger.yml: %v", err)
	}

	filter := doc.Components.Schemas["ReceiptPagedRequestFilter"]
	customFields, declared := filter.Properties["customFields"]
	if !declared {
		t.Fatal("ReceiptPagedRequestFilter does not declare customFields")
	}
	for _, required := range filter.Required {
		if required == "customFields" {
			t.Error("customFields must stay optional: saved filters and older clients omit it")
		}
	}
	if customFields.Type != "array" || customFields.Items["$ref"] != "#/components/schemas/ReceiptCustomFieldFilter" {
		t.Errorf("customFields must be an array of ReceiptCustomFieldFilter, got type=%v items=%v",
			customFields.Type, customFields.Items)
	}

	condition, ok := doc.Components.Schemas["ReceiptCustomFieldFilter"]
	if !ok {
		t.Fatal("swagger.yml is missing the ReceiptCustomFieldFilter schema")
	}
	operation := condition.Properties["operation"]
	if operation.Type != "string" || len(operation.Enum) > 0 || operation.Ref != "" {
		t.Errorf("operation must be a plain string, got type=%v enum=%v $ref=%q", operation.Type, operation.Enum, operation.Ref)
	}
	value, declared := condition.Properties["value"]
	if !declared {
		t.Fatal("ReceiptCustomFieldFilter does not declare value")
	}
	if value.Type != nil || value.Ref != "" || len(value.Enum) > 0 {
		t.Errorf("value must stay untyped: it is a string, a number, a boolean or a list by field type")
	}
	if customFieldId := condition.Properties["customFieldId"]; customFieldId.Type != "integer" {
		t.Errorf("customFieldId must be an integer, got %v", customFieldId.Type)
	}
	for _, required := range condition.Required {
		if required == "value" {
			t.Error("value must stay optional: WITHIN_CURRENT_MONTH carries none")
		}
	}
}

// The Go side of the same rule: a filter without conditions, and a condition
// without a value, serialize with the key absent rather than null.
func TestReceiptCustomFieldFilterOmitsEmptyKeys(t *testing.T) {
	encoded, err := json.Marshal(ReceiptPagedRequestFilter{})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(encoded), "customFields") {
		t.Errorf("empty filter serialized customFields: %s", encoded)
	}

	encoded, err = json.Marshal(ReceiptCustomFieldFilter{CustomFieldId: 1, Operation: WITHIN_CURRENT_MONTH})
	if err != nil {
		t.Fatal(err)
	}
	if string(encoded) != `{"customFieldId":1,"operation":"WITHIN_CURRENT_MONTH"}` {
		t.Errorf("condition serialized as %s", encoded)
	}
}

func TestIsKnownFilterOperation(t *testing.T) {
	for _, operation := range []FilterOperation{CONTAINS, EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH} {
		if !IsKnownFilterOperation(operation) {
			t.Errorf("%q should be known", operation)
		}
	}
	for _, operation := range []FilterOperation{"", "LIKE", "equals", "EQUALS "} {
		if IsKnownFilterOperation(operation) {
			t.Errorf("%q should not be known", operation)
		}
	}
}
