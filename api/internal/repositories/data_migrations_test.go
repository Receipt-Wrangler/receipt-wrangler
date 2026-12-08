package repositories

import (
	"database/sql"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/utils"
	"testing"
	"time"
)

// The legacy user_role column was removed from the User model, so AutoMigrate no longer
// creates it on the test database. assignLegacyEquivalentRoles still reads it as a raw
// string column on installs upgraded from the legacy schema, guarded by HasColumn. These
// helpers reconstruct (and tear down) that physical column so the back-fill can be
// exercised end to end. They are idempotent and guarded by HasColumn because the test DB
// schema persists across subtests (TruncateTestDb only deletes rows).
//
// group_role is different: GroupMember.GroupRole was re-declared on the model (nullable,
// json:"-") to satisfy the leftover NOT NULL group_role column on upgraded installs, so
// AutoMigrate now always creates it. It is therefore never added or dropped here — doing so
// would leave a field-without-column state that breaks group_members inserts elsewhere in
// this package's test run.

func ensureLegacyUserRoleColumn(t *testing.T) {
	db := GetDB()
	if !db.Migrator().HasColumn(&models.User{}, "user_role") {
		if err := db.Exec("ALTER TABLE users ADD COLUMN user_role text").Error; err != nil {
			utils.PrintTestError(t, err, "adding the legacy user_role column")
		}
	}
}

func dropLegacyUserRoleColumn(t *testing.T) {
	db := GetDB()
	if db.Migrator().HasColumn(&models.User{}, "user_role") {
		if err := db.Exec("ALTER TABLE users DROP COLUMN user_role").Error; err != nil {
			utils.PrintTestError(t, err, "dropping the legacy user_role column")
		}
	}
}

// setLegacyUserRole writes a value into the raw user_role column for one user.
func setLegacyUserRole(t *testing.T, userId uint, legacyRole string) {
	if err := GetDB().Model(&models.User{}).Where("id = ?", userId).
		UpdateColumn("user_role", legacyRole).Error; err != nil {
		utils.PrintTestError(t, err, "setting the legacy user_role column")
	}
}

// setLegacyGroupRole writes a value into the raw group_role column for one member.
func setLegacyGroupRole(t *testing.T, userId uint, groupId uint, legacyRole string) {
	if err := GetDB().Model(&models.GroupMember{}).
		Where("user_id = ? AND group_id = ?", userId, groupId).
		UpdateColumn("group_role", legacyRole).Error; err != nil {
		utils.PrintTestError(t, err, "setting the legacy group_role column")
	}
}

func appRoleIdByName(t *testing.T, name string) uint {
	var role models.AppRole
	if err := GetDB().Where("name = ?", name).First(&role).Error; err != nil {
		utils.PrintTestError(t, err, "an app role named "+name)
	}
	return role.ID
}

func groupRoleIdByName(t *testing.T, name string) uint {
	var role models.GroupRoleDefinition
	if err := GetDB().Where("name = ?", name).First(&role).Error; err != nil {
		utils.PrintTestError(t, err, "a group role named "+name)
	}
	return role.ID
}

func reloadUser(t *testing.T, id uint) models.User {
	var user models.User
	if err := GetDB().First(&user, id).Error; err != nil {
		utils.PrintTestError(t, err, "a user to reload")
	}
	return user
}

func reloadMember(t *testing.T, userId uint, groupId uint) models.GroupMember {
	var member models.GroupMember
	if err := GetDB().Where("user_id = ? AND group_id = ?", userId, groupId).First(&member).Error; err != nil {
		utils.PrintTestError(t, err, "a group member")
	}
	return member
}

func assertAppRoleId(t *testing.T, user models.User, expected uint) {
	if user.AppRoleID == nil || *user.AppRoleID != expected {
		utils.PrintTestError(t, user.AppRoleID, expected)
	}
}

func assertGroupRoleId(t *testing.T, member models.GroupMember, expected uint) {
	if member.GroupRoleID == nil || *member.GroupRoleID != expected {
		utils.PrintTestError(t, member.GroupRoleID, expected)
	}
}

func TestRunDataMigrationsAssignsLegacyEquivalentRoles(t *testing.T) {
	defer TruncateTestDb()
	defer dropLegacyUserRoleColumn(t)
	ensureLegacyUserRoleColumn(t)
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	// The legacy enum fields no longer exist on the Go models, so the rows are
	// created without them and the legacy user_role / group_role columns are
	// populated separately via raw column writes — exactly the on-disk shape an
	// upgraded install presents to the back-fill.
	admin := models.User{Username: "admin", Password: "password"}
	standard := models.User{Username: "standard", Password: "password"}
	viewerUser := models.User{Username: "viewer", Password: "password"}
	for _, user := range []*models.User{&admin, &standard, &viewerUser} {
		if err := db.Create(user).Error; err != nil {
			utils.PrintTestError(t, err, nil)
			return
		}
	}
	setLegacyUserRole(t, admin.ID, "ADMIN")
	setLegacyUserRole(t, standard.ID, "USER")
	setLegacyUserRole(t, viewerUser.ID, "USER")

	group := models.Group{Name: "migration-group"}
	if err := db.Create(&group).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	ownerMember := models.GroupMember{GroupID: group.ID, UserID: admin.ID}
	editorMember := models.GroupMember{GroupID: group.ID, UserID: standard.ID}
	viewerMember := models.GroupMember{GroupID: group.ID, UserID: viewerUser.ID}
	for _, member := range []*models.GroupMember{&ownerMember, &editorMember, &viewerMember} {
		if err := db.Create(member).Error; err != nil {
			utils.PrintTestError(t, err, nil)
			return
		}
	}
	setLegacyGroupRole(t, admin.ID, group.ID, "OWNER")
	setLegacyGroupRole(t, standard.ID, group.ID, "EDITOR")
	setLegacyGroupRole(t, viewerUser.ID, group.ID, "VIEWER")

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	assertAppRoleId(t, reloadUser(t, admin.ID), appRoleIdByName(t, LegacyAdminRoleName))
	assertAppRoleId(t, reloadUser(t, standard.ID), appRoleIdByName(t, LegacyUserRoleName))
	assertAppRoleId(t, reloadUser(t, viewerUser.ID), appRoleIdByName(t, LegacyUserRoleName))

	assertGroupRoleId(t, reloadMember(t, admin.ID, group.ID), groupRoleIdByName(t, LegacyOwnerRoleName))
	assertGroupRoleId(t, reloadMember(t, standard.ID, group.ID), groupRoleIdByName(t, LegacyEditorRoleName))
	assertGroupRoleId(t, reloadMember(t, viewerUser.ID, group.ID), groupRoleIdByName(t, LegacyViewerRoleName))

	var ledgerCount int64
	if err := db.Model(&models.DataMigration{}).Where("name = ?", assignLegacyEquivalentRolesMigration).Count(&ledgerCount).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if ledgerCount != 1 {
		utils.PrintTestError(t, ledgerCount, 1)
	}
}

func TestRunDataMigrationsIsIdempotent(t *testing.T) {
	defer TruncateTestDb()
	defer dropLegacyUserRoleColumn(t)
	ensureLegacyUserRoleColumn(t)
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	admin := models.User{Username: "admin", Password: "password"}
	if err := db.Create(&admin).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	setLegacyUserRole(t, admin.ID, "ADMIN")

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	assertAppRoleId(t, reloadUser(t, admin.ID), appRoleIdByName(t, LegacyAdminRoleName))

	var ledgerCount int64
	if err := db.Model(&models.DataMigration{}).Where("name = ?", assignLegacyEquivalentRolesMigration).Count(&ledgerCount).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if ledgerCount != 1 {
		utils.PrintTestError(t, ledgerCount, 1)
	}
}

func TestRunDataMigrationsSkipsWhenAlreadyApplied(t *testing.T) {
	defer TruncateTestDb()
	defer dropLegacyUserRoleColumn(t)
	ensureLegacyUserRoleColumn(t)
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	// Record the migration as already applied before any rows exist to assign.
	if err := db.Create(&models.DataMigration{Name: assignLegacyEquivalentRolesMigration, AppliedAt: time.Now()}).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	admin := models.User{Username: "admin", Password: "password"}
	if err := db.Create(&admin).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	setLegacyUserRole(t, admin.ID, "ADMIN")

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	// The ledger short-circuits the run, so the user is left unassigned.
	if reloadUser(t, admin.ID).AppRoleID != nil {
		utils.PrintTestError(t, reloadUser(t, admin.ID).AppRoleID, nil)
	}
}

func TestRunDataMigrationsDoesNotClobberExistingAssignment(t *testing.T) {
	defer TruncateTestDb()
	defer dropLegacyUserRoleColumn(t)
	ensureLegacyUserRoleColumn(t)
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	roleRepository := NewRoleRepository(nil)
	customAppRole, err := roleRepository.CreateAppRole("Custom Role", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	customGroupRole, err := roleRepository.CreateGroupRole("Custom Group Role", "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	admin := models.User{Username: "admin", Password: "password", AppRoleID: &customAppRole.ID}
	if err := db.Create(&admin).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	setLegacyUserRole(t, admin.ID, "ADMIN")

	group := models.Group{Name: "no-clobber-group"}
	if err := db.Create(&group).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	member := models.GroupMember{GroupID: group.ID, UserID: admin.ID, GroupRoleID: &customGroupRole.ID}
	if err := db.Create(&member).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	setLegacyGroupRole(t, admin.ID, group.ID, "OWNER")

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	// The IS NULL guard leaves an administrator's existing assignments intact,
	// for both the app role and the group role.
	assertAppRoleId(t, reloadUser(t, admin.ID), customAppRole.ID)
	assertGroupRoleId(t, reloadMember(t, admin.ID, group.ID), customGroupRole.ID)
}

func TestRunDataMigrationsSkipsBackfillWhenLegacyColumnsAbsent(t *testing.T) {
	defer TruncateTestDb()

	// A fresh install never had the legacy user_role column. Make sure it is absent
	// (a prior subtest may have added it), then confirm the HasColumn guard makes the
	// app back-fill a no-op rather than failing with "no such column". The group_role
	// column is always present now (GroupMember.GroupRole is back on the model), but a
	// fresh member's value is "" — which matches no legacy enum — so the group back-fill
	// is likewise a no-op.
	dropLegacyUserRoleColumn(t)
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	user := models.User{Username: "fresh", Password: "password"}
	if err := db.Create(&user).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	group := models.Group{Name: "fresh-group"}
	if err := db.Create(&group).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	member := models.GroupMember{GroupID: group.ID, UserID: user.ID}
	if err := db.Create(&member).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, "no error when the legacy columns are absent")
		return
	}

	// With no legacy values to read, the back-fill leaves both FKs as they were
	// (nil) instead of assigning a role.
	if reloadUser(t, user.ID).AppRoleID != nil {
		utils.PrintTestError(t, reloadUser(t, user.ID).AppRoleID, nil)
	}
	if reloadMember(t, user.ID, group.ID).GroupRoleID != nil {
		utils.PrintTestError(t, reloadMember(t, user.ID, group.ID).GroupRoleID, nil)
	}

	// The migration still records its ledger row (it ran successfully, just with
	// nothing to back-fill).
	var ledgerCount int64
	if err := db.Model(&models.DataMigration{}).Where("name = ?", assignLegacyEquivalentRolesMigration).Count(&ledgerCount).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if ledgerCount != 1 {
		utils.PrintTestError(t, ledgerCount, 1)
	}
}

func TestRunDataMigrationsRollsBackOnFailure(t *testing.T) {
	defer TruncateTestDb()
	defer dropLegacyUserRoleColumn(t)
	ensureLegacyUserRoleColumn(t)
	db := GetDB()

	// Intentionally skip SeedSystemRoles so the migration's first role lookup
	// fails with ErrRecordNotFound, exercising the error path.
	admin := models.User{Username: "admin", Password: "password"}
	if err := db.Create(&admin).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	setLegacyUserRole(t, admin.ID, "ADMIN")

	if err := RunDataMigrations(); err == nil {
		utils.PrintTestError(t, nil, "an error because the legacy roles are not seeded")
	}

	// The transaction rolls back: no ledger row is written, so the migration
	// retries on the next boot.
	var ledgerCount int64
	if err := db.Model(&models.DataMigration{}).Where("name = ?", assignLegacyEquivalentRolesMigration).Count(&ledgerCount).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if ledgerCount != 0 {
		utils.PrintTestError(t, ledgerCount, 0)
	}

	// And no partial assignment persisted.
	if reloadUser(t, admin.ID).AppRoleID != nil {
		utils.PrintTestError(t, reloadUser(t, admin.ID).AppRoleID, nil)
	}
}

// TestRunDataMigrationsRemovesRetiredAppReceiptHistoryRead covers a database that
// ran the build where the receipt history was an app permission: the retired key
// is deleted from every app role, and nothing else on those roles is touched.
func TestRunDataMigrationsRemovesRetiredAppReceiptHistoryRead(t *testing.T) {
	defer TruncateTestDb()
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	custom := models.AppRole{Name: "History Reader"}
	if err := db.Create(&custom).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	adminId := appRoleIdByName(t, LegacyAdminRoleName)
	for _, roleId := range []uint{adminId, custom.ID} {
		row := models.AppRolePermission{AppRoleID: roleId, Permission: retiredAppReceiptHistoryRead}
		if err := db.Create(&row).Error; err != nil {
			utils.PrintTestError(t, err, nil)
			return
		}
	}
	kept := models.AppRolePermission{AppRoleID: custom.ID, Permission: permissions.AppReceiptsSearch}
	if err := db.Create(&kept).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	var retired int64
	db.Model(&models.AppRolePermission{}).Where("permission = ?", retiredAppReceiptHistoryRead).Count(&retired)
	if retired != 0 {
		utils.PrintTestError(t, retired, 0)
	}

	var customKeys []string
	db.Model(&models.AppRolePermission{}).Where("app_role_id = ?", custom.ID).Pluck("permission", &customKeys)
	if len(customKeys) != 1 || customKeys[0] != permissions.AppReceiptsSearch {
		utils.PrintTestError(t, customKeys, []string{permissions.AppReceiptsSearch})
	}

	var adminKeys int64
	db.Model(&models.AppRolePermission{}).Where("app_role_id = ?", adminId).Count(&adminKeys)
	if adminKeys != int64(len(permissions.LegacyAppAdminKeys())) {
		utils.PrintTestError(t, adminKeys, len(permissions.LegacyAppAdminKeys()))
	}
}

func TestRunDataMigrationsMovesEasyOcrToTesseract(t *testing.T) {
	defer TruncateTestDb()
	if err := SeedSystemRoles(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	db := GetDB()

	prompt := models.Prompt{Name: "ocr-migration-prompt", Prompt: "Receipt: @ocrText"}
	if err := db.Create(&prompt).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	// storedEngine is what the row holds before the migration; nil means no engine at all
	// (a vision-model setting). The EasyOCR values are written raw, because OcrEngine.Value()
	// no longer accepts them.
	tesseract := string(models.TESSERACT_NEW)
	legacyTesseract := string(models.TESSERACT)
	easyOcr := "EASY_OCR"
	legacyEasyOcr := "easyOcr"
	rows := []struct {
		name         string
		storedEngine *string
		expected     *string
	}{
		{"easy-ocr", &easyOcr, &tesseract},
		{"legacy-easy-ocr", &legacyEasyOcr, &tesseract},
		{"tesseract", &tesseract, &tesseract},
		{"legacy-tesseract", &legacyTesseract, &legacyTesseract},
		{"vision", nil, nil},
	}

	ids := make([]uint, len(rows))
	for i, row := range rows {
		settings := models.ReceiptProcessingSettings{
			Name:          row.name,
			AiType:        models.OLLAMA,
			Url:           "http://localhost:11434",
			PromptId:      prompt.ID,
			IsVisionModel: row.storedEngine == nil,
		}
		if err := db.Create(&settings).Error; err != nil {
			utils.PrintTestError(t, err, nil)
			return
		}
		ids[i] = settings.ID
		if row.storedEngine != nil {
			if err := db.Exec("UPDATE receipt_processing_settings SET ocr_engine = ? WHERE id = ?",
				*row.storedEngine, settings.ID).Error; err != nil {
				utils.PrintTestError(t, err, nil)
				return
			}
		}
	}

	if err := RunDataMigrations(); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	for i, row := range rows {
		var stored sql.NullString
		if err := db.Raw("SELECT ocr_engine FROM receipt_processing_settings WHERE id = ?", ids[i]).
			Scan(&stored).Error; err != nil {
			utils.PrintTestError(t, err, nil)
			return
		}
		switch {
		case row.expected == nil && stored.Valid && stored.String != "":
			utils.PrintTestError(t, row.name+": "+stored.String, "no engine")
		case row.expected != nil && stored.String != *row.expected:
			utils.PrintTestError(t, row.name+": "+stored.String, *row.expected)
		}
	}
}

// TestNewGroupMemberPopulatesLegacyGroupRoleColumn guards the upgrade fix: on databases
// upgraded from before the role rework the obsolete group_role column survives NOT NULL
// with no default. The re-declared GroupMember.GroupRole field makes GORM write a value
// on every INSERT, so the constraint is satisfied and new group_members rows can be
// created again. Here we assert that mechanism — a freshly created member persists a
// non-NULL group_role (it is written, not omitted) — which is exactly what keeps the
// leftover NOT NULL constraint from rejecting the insert.
func TestNewGroupMemberPopulatesLegacyGroupRoleColumn(t *testing.T) {
	defer TruncateTestDb()
	db := GetDB()

	user := models.User{Username: "legacy-col", Password: "password"}
	if err := db.Create(&user).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	group := models.Group{Name: "legacy-col-group"}
	if err := db.Create(&group).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	member := models.GroupMember{GroupID: group.ID, UserID: user.ID}
	if err := db.Create(&member).Error; err != nil {
		utils.PrintTestError(t, err, "creating a group member must not violate the legacy NOT NULL group_role column")
		return
	}

	var groupRole sql.NullString
	row := db.Raw("SELECT group_role FROM group_members WHERE user_id = ? AND group_id = ?", user.ID, group.ID).Row()
	if err := row.Scan(&groupRole); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if !groupRole.Valid {
		utils.PrintTestError(t, "group_role was NULL", "a non-NULL group_role value written on INSERT")
	}
}
