package repositories

import (
	"receipt-wrangler/api/internal/models"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// Name of the one-time migration that assigns the seeded legacy-equivalent roles
// to existing users and group members.
const assignLegacyEquivalentRolesMigration = "assign-legacy-equivalent-roles"

// Name of the one-time migration that removes the retired app-scoped receipt
// history permission from app roles.
const removeAppReceiptHistoryReadMigration = "remove-app-receipt-history-read"

// Name of the one-time migration that moves processing settings off the removed EasyOCR
// engine and onto Tesseract, stored under its canonical spelling.
const migrateEasyOcrToTesseractMigration = "migrate-easy-ocr-to-tesseract"

// nonCanonicalOcrEngines are the stored values that are not models.TESSERACT_NEW: the two
// spellings the removed EasyOCR engine was stored under (the legacy config-file value and the
// API enum value), plus the legacy lowercase Tesseract, which the API never documented. The
// EasyOCR values are plain strings because their models.OcrEngine constants are gone.
var nonCanonicalOcrEngines = []string{"easyOcr", "EASY_OCR", string(models.TESSERACT)}

// retiredAppReceiptHistoryRead gated the receipt history before it became the
// group permission group.receipts.history.read. It never shipped in a release,
// but databases that ran the unreleased build hold it: Legacy Admin picked it up
// through the seeder's add-only reconciliation, which never takes a key back out.
const retiredAppReceiptHistoryRead = "app.receipt-history.read"

// dataMigration is a single one-time data migration. Each runs at most once per
// database; once applied it is recorded in the data_migrations ledger so it is
// skipped on subsequent boots.
type dataMigration struct {
	name string
	run  func(tx *gorm.DB) error
}

// dataMigrations is the ordered registry of one-time data migrations. New
// migrations are appended here.
var dataMigrations = []dataMigration{
	{name: assignLegacyEquivalentRolesMigration, run: assignLegacyEquivalentRoles},
	{name: removeAppReceiptHistoryReadMigration, run: removeAppReceiptHistoryRead},
	{name: migrateEasyOcrToTesseractMigration, run: migrateEasyOcrToTesseract},
}

// RunDataMigrations applies any registered one-time data migrations that have
// not yet been recorded in the data_migrations ledger. Each migration claims its
// ledger row and runs in the same transaction, so a failure rolls back cleanly
// and the migration retries on the next boot.
func RunDataMigrations() error {
	db := GetDB()

	for _, migration := range dataMigrations {
		err := db.Transaction(func(tx *gorm.DB) error {
			// Atomically claim the migration. A conflict on the unique name means
			// it was already applied (or claimed by a concurrent boot), so skip —
			// this keeps concurrent startups from both running the migration or
			// failing startup on the unique constraint.
			claim := tx.Clauses(clause.OnConflict{DoNothing: true}).
				Create(&models.DataMigration{Name: migration.name, AppliedAt: time.Now()})
			if claim.Error != nil {
				return claim.Error
			}
			if claim.RowsAffected == 0 {
				return nil
			}
			return migration.run(tx)
		})
		if err != nil {
			return err
		}
	}

	return nil
}

// assignLegacyEquivalentRoles back-fills the new role assignments from the
// legacy UserRole / GroupRole enums so existing installs upgrade with zero
// behavior change: every user is assigned the app role and every group member
// the group role that reproduces its legacy capabilities.
//
// Updates are guarded by "... IS NULL" so an assignment an administrator has
// already made through the new role UI is never overwritten.
func assignLegacyEquivalentRoles(tx *gorm.DB) error {
	// The legacy UserRole / GroupRole enums have been removed from the Go models,
	// but the physical user_role / group_role columns are intentionally retained on
	// existing installs (GORM never drops them) so this back-fill can read them. The
	// values are matched as plain strings, and each loop is guarded by HasColumn so
	// fresh installs — which never create the columns — skip cleanly instead of
	// failing with "no such column".
	appRoleByLegacy := []struct {
		legacyRole string
		roleName   string
	}{
		{"ADMIN", LegacyAdminRoleName},
		{"USER", LegacyUserRoleName},
	}
	if tx.Migrator().HasColumn(&models.User{}, "user_role") {
		for _, mapping := range appRoleByLegacy {
			var role models.AppRole
			if err := tx.Where("name = ?", mapping.roleName).First(&role).Error; err != nil {
				return err
			}
			if err := tx.Model(&models.User{}).
				Where("user_role = ? AND app_role_id IS NULL", mapping.legacyRole).
				Update("app_role_id", role.ID).Error; err != nil {
				return err
			}
		}
	}

	groupRoleByLegacy := []struct {
		legacyRole string
		roleName   string
	}{
		{"OWNER", LegacyOwnerRoleName},
		{"EDITOR", LegacyEditorRoleName},
		{"VIEWER", LegacyViewerRoleName},
	}
	if tx.Migrator().HasColumn(&models.GroupMember{}, "group_role") {
		for _, mapping := range groupRoleByLegacy {
			var role models.GroupRoleDefinition
			if err := tx.Where("name = ?", mapping.roleName).First(&role).Error; err != nil {
				return err
			}
			if err := tx.Model(&models.GroupMember{}).
				Where("group_role = ? AND group_role_id IS NULL", mapping.legacyRole).
				Update("group_role_id", role.ID).Error; err != nil {
				return err
			}
		}
	}

	return nil
}

// removeAppReceiptHistoryRead deletes the retired key from every app role. Left
// in place, it grants nothing, but a custom role still carrying it is refused on
// its next save, because every permission on a role must exist in the registry.
func removeAppReceiptHistoryRead(tx *gorm.DB) error {
	return tx.Where("permission = ?", retiredAppReceiptHistoryRead).Delete(&models.AppRolePermission{}).Error
}

// migrateEasyOcrToTesseract moves every processing setting that used EasyOCR onto Tesseract,
// the only engine left, and rewrites the legacy lowercase "tesseract" to "TESSERACT". OCR
// itself already runs Tesseract whatever the stored value is, so this is about the record: the
// desktop shows the engine through its options list, where neither EASY_OCR nor "tesseract"
// has an entry, and the settings command now rejects EASY_OCR on save. Writes store the
// canonical value from here on (models.OcrEngine.Canonical).
func migrateEasyOcrToTesseract(tx *gorm.DB) error {
	return tx.Model(&models.ReceiptProcessingSettings{}).
		Where("ocr_engine IN ?", nonCanonicalOcrEngines).
		UpdateColumn("ocr_engine", string(models.TESSERACT_NEW)).Error
}
