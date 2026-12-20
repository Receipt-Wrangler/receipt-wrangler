package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/services"
	"receipt-wrangler/api/internal/utils"
	"strings"
	"sync/atomic"
	"testing"

	jwtmiddleware "github.com/auth0/go-jwt-middleware/v2"
)

// Magic fill by stored image id returns what the AI read off the receipt's image,
// so it has to follow the same rules as reading the receipt itself: permission to
// read receipts, paid-by visibility and member isolation (GHSA-wrmf-rg69-3qcv).

const extractedReceiptName = "Extracted From Image"

var magicFillMemberPerms = []string{permissions.GroupReceiptsRead, permissions.GroupReceiptsMagicFill}

// seedMagicFillAi configures receipt processing against a local AI that reads
// extractedReceiptName off every image, and returns how often it was called.
// Magic fill therefore really works here: a missing check returns 200 and the
// extracted data, rather than failing later for want of configuration.
func seedMagicFillAi(t *testing.T) *atomic.Int32 {
	t.Helper()
	t.Setenv("BASE_PATH", t.TempDir())
	// The first system settings row wins, and an earlier test may have left one.
	repositories.TruncateTestDb()
	db := repositories.GetDB()

	calls := &atomic.Int32{}
	ai := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		io.WriteString(w, `{"message":{"role":"assistant","content":"{\"name\":\"`+extractedReceiptName+`\",\"amount\":\"10\"}"},"done":true}`)
	}))
	t.Cleanup(ai.Close)

	prompt := models.Prompt{Name: "magic-fill-prompt", Prompt: "Extract: @ocrText"}
	if err := db.Create(&prompt).Error; err != nil {
		t.Fatalf("seed prompt: %v", err)
	}
	settings := models.ReceiptProcessingSettings{
		Name:          "magic-fill-settings",
		AiType:        models.OLLAMA,
		Url:           ai.URL,
		Model:         "m",
		IsVisionModel: true,
		PromptId:      prompt.ID,
	}
	if err := db.Create(&settings).Error; err != nil {
		t.Fatalf("seed processing settings: %v", err)
	}
	if err := db.Create(&models.SystemSettings{ReceiptProcessingSettingsId: &settings.ID}).Error; err != nil {
		t.Fatalf("seed system settings: %v", err)
	}

	return calls
}

func seedMagicFillGroup(t *testing.T, isolateMembers bool) uint {
	t.Helper()
	services.ClearRolePermissionCacheForTests()
	services.ClearGroupRoleGrantCacheForTests()

	group := models.Group{Name: "magic-fill-group", IsolateMembers: isolateMembers}
	if err := repositories.GetDB().Create(&group).Error; err != nil {
		t.Fatalf("seed group: %v", err)
	}
	cleanUpGroupDir(t, group.ID)
	return group.ID
}

type magicFillRole struct {
	perms          []string
	paidBy         []uint
	includeOwn     bool
	seesAllMembers bool
}

func addMagicFillMember(t *testing.T, groupId uint, userId uint, role magicFillRole) {
	t.Helper()
	created, err := repositories.NewRoleRepository(nil).CreateGroupRole(
		"Magic Fill Role "+utils.UintToString(groupId)+"-"+utils.UintToString(userId), "", role.perms, nil, nil, role.paidBy, role.includeOwn, role.seesAllMembers)
	if err != nil {
		t.Fatalf("seed role: %v", err)
	}
	member := models.GroupMember{GroupID: groupId, UserID: userId, GroupRoleID: &created.ID}
	if err := repositories.GetDB().Create(&member).Error; err != nil {
		t.Fatalf("seed member: %v", err)
	}
}

// magicFillStoredImage runs magic fill as userId on an already uploaded image.
func magicFillStoredImage(userId uint, receiptImageId uint) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	r := httptest.NewRequest("POST", "/api/receiptImage/magicFill?receiptImageId="+utils.UintToString(receiptImageId), nil)
	r = r.WithContext(context.WithValue(r.Context(), jwtmiddleware.ContextKey{}, claimsForUser(userId)))
	MagicFillFromImage(w, r)
	return w
}

// magicFillUpload runs magic fill as userId on a file that is not stored yet.
func magicFillUpload(t *testing.T, userId uint) *httptest.ResponseRecorder {
	t.Helper()
	body := &bytes.Buffer{}
	writer := multipart.NewWriter(body)
	part, err := writer.CreateFormFile("file", "receipt.jpg")
	if err != nil {
		t.Fatalf("create file part: %v", err)
	}
	part.Write(readHandlerTestJpg(t))
	if err := writer.Close(); err != nil {
		t.Fatalf("close writer: %v", err)
	}

	w := httptest.NewRecorder()
	r := httptest.NewRequest("POST", "/api/receiptImage/magicFill", body)
	r.Header.Set("Content-Type", writer.FormDataContentType())
	r = r.WithContext(context.WithValue(r.Context(), jwtmiddleware.ContextKey{}, claimsForUser(userId)))
	MagicFillFromImage(w, r)
	return w
}

func assertMagicFilled(t *testing.T, w *httptest.ResponseRecorder, aiCalls *atomic.Int32) {
	t.Helper()
	assertStatus(t, w, http.StatusOK)

	var command commands.UpsertReceiptCommand
	if err := json.Unmarshal(w.Body.Bytes(), &command); err != nil {
		t.Fatalf("decode response %q: %v", w.Body.String(), err)
	}
	if command.Name != extractedReceiptName {
		t.Errorf("name = %q, want %q", command.Name, extractedReceiptName)
	}
	if n := aiCalls.Load(); n != 1 {
		t.Errorf("the AI was called %d times, want 1", n)
	}
}

// assertMagicFillRefused checks that the request was refused before the image was
// read, not merely kept out of the response: processing it would send the image to
// the AI provider.
func assertMagicFillRefused(t *testing.T, w *httptest.ResponseRecorder, aiCalls *atomic.Int32) {
	t.Helper()
	assertStatus(t, w, http.StatusForbidden)
	if strings.Contains(w.Body.String(), extractedReceiptName) {
		t.Errorf("the response discloses the receipt: %s", w.Body.String())
	}
	if n := aiCalls.Load(); n != 0 {
		t.Errorf("the AI was called %d times, want 0", n)
	}
	if n := countRows(t, &models.SystemTask{}); n != 0 {
		t.Errorf("%d system tasks recorded, want 0", n)
	}
}

func TestMagicFillStoredImageDenied(t *testing.T) {
	tests := map[string]struct {
		isolateMembers bool
		// viewerRole is the caller's role, or nil when they are not a member. It is
		// given the one payer the role may see, who is not the receipt's payer.
		viewerRole func(allowedPayerId uint) *magicFillRole
	}{
		"payer hidden by the role's paid-by filter": {
			viewerRole: func(allowedPayerId uint) *magicFillRole {
				return &magicFillRole{perms: magicFillMemberPerms, paidBy: []uint{allowedPayerId}}
			},
		},
		"role limited to the caller's own receipts": {
			viewerRole: func(uint) *magicFillRole {
				return &magicFillRole{perms: magicFillMemberPerms, includeOwn: true}
			},
		},
		"payer hidden by member isolation": {
			isolateMembers: true,
			viewerRole: func(uint) *magicFillRole {
				return &magicFillRole{perms: magicFillMemberPerms}
			},
		},
		"visible receipt but no magic fill permission": {
			viewerRole: func(uint) *magicFillRole {
				return &magicFillRole{perms: []string{permissions.GroupReceiptsRead}}
			},
		},
		"magic fill permission but not allowed to read receipts": {
			viewerRole: func(uint) *magicFillRole {
				return &magicFillRole{perms: []string{permissions.GroupReceiptsMagicFill}}
			},
		},
		"not a member of the group": {
			viewerRole: func(uint) *magicFillRole { return nil },
		},
	}

	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			defer repositories.TruncateTestDb()
			aiCalls := seedMagicFillAi(t)
			groupId := seedMagicFillGroup(t, test.isolateMembers)
			viewerId := seedIsoHandlerUser(t, "viewer")
			payerId := seedIsoHandlerUser(t, "payer")
			allowedPayerId := seedIsoHandlerUser(t, "allowed-payer")
			addMagicFillMember(t, groupId, payerId, magicFillRole{perms: magicFillMemberPerms})
			if role := test.viewerRole(allowedPayerId); role != nil {
				addMagicFillMember(t, groupId, viewerId, *role)
			}
			image := addStoredImage(t, seedReceipt(t, groupId, payerId, 0), "receipt.jpg")

			w := magicFillStoredImage(viewerId, image.ID)

			assertMagicFillRefused(t, w, aiCalls)

			// Image ids are sequential, so a refusal must not say whether one exists.
			unknown := magicFillStoredImage(viewerId, image.ID+1000)
			assertStatus(t, unknown, http.StatusForbidden)
			if unknown.Body.String() != w.Body.String() {
				t.Errorf("an unknown image answers %q but a refused one %q", unknown.Body.String(), w.Body.String())
			}
		})
	}
}

func TestMagicFillStoredImageAllowed(t *testing.T) {
	tests := map[string]struct {
		isolateMembers bool
		ownReceipt     bool
		payerSeesAll   bool
		viewerRole     func(payerId uint) magicFillRole
	}{
		"no visibility restriction": {
			viewerRole: func(uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms}
			},
		},
		"payer granted by the role's paid-by filter": {
			viewerRole: func(payerId uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms, paidBy: []uint{payerId}}
			},
		},
		"own receipt under a role limited to own receipts": {
			ownReceipt: true,
			viewerRole: func(uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms, includeOwn: true}
			},
		},
		"own receipt in an isolated group": {
			isolateMembers: true,
			ownReceipt:     true,
			viewerRole: func(uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms}
			},
		},
		"supervisor's receipt in an isolated group": {
			isolateMembers: true,
			payerSeesAll:   true,
			viewerRole: func(uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms}
			},
		},
		"supervisor reading a member's receipt in an isolated group": {
			isolateMembers: true,
			viewerRole: func(uint) magicFillRole {
				return magicFillRole{perms: magicFillMemberPerms, seesAllMembers: true}
			},
		},
	}

	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			defer repositories.TruncateTestDb()
			aiCalls := seedMagicFillAi(t)
			groupId := seedMagicFillGroup(t, test.isolateMembers)
			viewerId := seedIsoHandlerUser(t, "viewer")
			payerId := seedIsoHandlerUser(t, "payer")
			addMagicFillMember(t, groupId, payerId, magicFillRole{perms: magicFillMemberPerms, seesAllMembers: test.payerSeesAll})
			addMagicFillMember(t, groupId, viewerId, test.viewerRole(payerId))
			if test.ownReceipt {
				payerId = viewerId
			}
			image := addStoredImage(t, seedReceipt(t, groupId, payerId, 0), "receipt.jpg")

			assertMagicFilled(t, magicFillStoredImage(viewerId, image.ID), aiCalls)
		})
	}
}

// Magic fill on the caller's own upload reads no stored receipt, so visibility
// restrictions do not apply to it.
func TestMagicFillUploadUnaffectedByVisibility(t *testing.T) {
	defer repositories.TruncateTestDb()
	aiCalls := seedMagicFillAi(t)
	groupId := seedMagicFillGroup(t, true)
	viewerId := seedIsoHandlerUser(t, "viewer")
	addMagicFillMember(t, groupId, viewerId, magicFillRole{perms: magicFillMemberPerms, includeOwn: true})

	assertMagicFilled(t, magicFillUpload(t, viewerId), aiCalls)
}

// An upload names no group, so it needs a group of the caller's that grants magic
// fill. Every user has a role in their own "All" group, normally an unrestricted
// one, so that group must not count or the check would refuse nobody.
func TestMagicFillUploadRequiresPermission(t *testing.T) {
	canMagicFill := &magicFillRole{perms: magicFillMemberPerms}
	readOnly := &magicFillRole{perms: []string{permissions.GroupReceiptsRead}}
	magicFillOnly := &magicFillRole{perms: []string{permissions.GroupReceiptsMagicFill}}

	tests := map[string]struct {
		// groupRoles is the caller's role in each of their groups, nil for a
		// membership that has no role.
		groupRoles []*magicFillRole
		allowed    bool
	}{
		"no group but All":               {},
		"no role grants magic fill":      {groupRoles: []*magicFillRole{readOnly, readOnly}},
		"membership without a role":      {groupRoles: []*magicFillRole{nil}},
		"one of several roles grants it": {groupRoles: []*magicFillRole{readOnly, canMagicFill}, allowed: true},
		// Nothing stored is read, so permission to read receipts is not needed.
		"granted without receipt read": {groupRoles: []*magicFillRole{magicFillOnly}, allowed: true},
	}

	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			defer repositories.TruncateTestDb()
			aiCalls := seedMagicFillAi(t)
			userId := seedIsoHandlerUser(t, "uploader")

			allGroupId := seedMagicFillGroup(t, false)
			if err := repositories.GetDB().Model(&models.Group{}).Where("id = ?", allGroupId).Update("is_all_group", true).Error; err != nil {
				t.Fatalf("mark the All group: %v", err)
			}
			addMagicFillMember(t, allGroupId, userId, *canMagicFill)

			for _, role := range test.groupRoles {
				groupId := seedMagicFillGroup(t, false)
				if role != nil {
					addMagicFillMember(t, groupId, userId, *role)
					continue
				}
				if err := repositories.GetDB().Create(&models.GroupMember{GroupID: groupId, UserID: userId}).Error; err != nil {
					t.Fatalf("seed member: %v", err)
				}
			}

			w := magicFillUpload(t, userId)

			if test.allowed {
				assertMagicFilled(t, w, aiCalls)
			} else {
				assertMagicFillRefused(t, w, aiCalls)
			}
		})
	}
}
