package repositories

import (
	"errors"
	"fmt"
	"path/filepath"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/constants"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/reporting/receiptsource"
	"receipt-wrangler/api/internal/utils"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

type ReceiptRepository struct {
	BaseRepository
}

func NewReceiptRepository(tx *gorm.DB) ReceiptRepository {
	repository := ReceiptRepository{BaseRepository: BaseRepository{
		DB: GetDB(),
		TX: tx,
	}}
	return repository
}

func (repository ReceiptRepository) BeforeUpdateReceipt(currentReceipt models.Receipt, updatedReceipt models.Receipt) (err error) {
	db := repository.GetDB()
	if updatedReceipt.GroupId > 0 && currentReceipt.GroupId != updatedReceipt.GroupId && len(currentReceipt.ImageFiles) > 0 {
		var oldGroup models.Group
		var newGroup models.Group

		err = db.Table("groups").Where("id = ?", currentReceipt.GroupId).Select("id", "name").Find(&oldGroup).Error
		if err != nil {
			return err
		}

		err = db.Table("groups").Where("id = ?", updatedReceipt.GroupId).Select("id", "name").Find(&newGroup).Error
		if err != nil {
			return err
		}

		oldGroupPath, err := utils.BuildGroupPathString(utils.UintToString(oldGroup.ID), oldGroup.Name)
		if err != nil {
			return err
		}

		newGroupPath, err := utils.BuildGroupPathString(utils.UintToString(newGroup.ID), newGroup.Name)
		if err != nil {
			return err
		}

		for _, fileData := range currentReceipt.ImageFiles {
			filename := utils.BuildFileName(utils.UintToString(currentReceipt.ID), utils.UintToString(fileData.ID), fileData.Name)

			oldFilePath := filepath.Join(oldGroupPath, filename)
			newFilePathPath := filepath.Join(newGroupPath, filename)

			err := utils.RenameDataPath(oldFilePath, newFilePathPath)
			if err != nil {
				return err
			}
		}

	}

	return nil
}

// ReceiptUpdateDescriptionVersion marks the format of a RECEIPT_UPDATED
// system task's description, stored under its "version" key. The desktop reads
// it to decide how far to trust the "before" snapshot:
//
//   - 1 (no "version" key): "before" was loaded one level deep, so it lacks
//     item categories/tags/linked items and custom field definitions, and it
//     lists linked items as top-level items.
//   - 2: "before" is loaded with GetFullyLoadedReceiptById, like "after".
//
// Bump it whenever the snapshot format changes.
const ReceiptUpdateDescriptionVersion = 2

func createFailedUpdateSystemTask(command commands.UpsertSystemTaskCommand, err error) {
	endedAt := time.Now()
	command.EndedAt = &endedAt
	command.Status = models.SYSTEM_TASK_FAILED
	command.ResultDescription = err.Error()

	repository := NewSystemTaskRepository(nil)
	repository.CreateSystemTask(command)
}

// NormalizeReceiptCalendarDates stores a receipt's Date and every DATE custom
// field value as midnight UTC of the calendar day the client wrote. They are
// calendar days, not moments: the day must not shift with the app time zone, so
// it is pinned to one canonical instant and always read back in UTC.
//
// "As written" means the value's own offset is kept when the day is read, never
// converted: a browser's local midnight ("2026-09-01T00:00:00-04:00"), an AI's
// midnight UTC and an older mobile build's local wall time sent with a literal
// Z all name Sep 1. CreateReceipt and UpdateReceipt are the chokepoints every
// writer reaches (the form, quick scan, email, AI and single-call create), so
// both apply this and NormalizeReceiptAmounts; DuplicateReceipt, which writes
// its copy directly, applies the amount rule itself.
// Values already stored are left alone; they are read by their UTC day.
func NormalizeReceiptCalendarDates(receipt *models.Receipt) {
	receipt.Date = utils.CalendarDayUTC(receipt.Date)

	for index := range receipt.CustomFields {
		dateValue := receipt.CustomFields[index].DateValue
		if dateValue == nil {
			continue
		}

		normalized := utils.CalendarDayUTC(*dateValue)
		receipt.CustomFields[index].DateValue = &normalized
	}
}

func (repository ReceiptRepository) UpdateReceipt(id string, command commands.UpsertReceiptCommand, userId uint) (models.Receipt, error) {
	db := repository.GetDB()

	receiptId, err := utils.StringToUint(id)
	if err != nil {
		return models.Receipt{}, err
	}
	var currentReceipt models.Receipt
	recorder := NewReceiptChangeRecorder(userId, receiptId)

	updatedReceipt, err := command.ToReceipt()
	if err != nil {
		recorder.RecordFailure(err)
		return models.Receipt{}, err
	}
	NormalizeReceiptCalendarDates(&updatedReceipt)
	NormalizeReceiptAmounts(&updatedReceipt, CurrencyHidesDecimalPlaces(repository.TX))

	err = db.Table("receipts").Where("id = ?", id).Preload(clause.Associations).Find(&currentReceipt).Error
	if err != nil {
		recorder.RecordFailure(err)
		return models.Receipt{}, err
	}

	// NOTE: ID and field used for afterReceiptUpdated
	updatedReceipt.ID = currentReceipt.ID
	updatedReceipt.ResolvedDate = currentReceipt.ResolvedDate

	// The "before" snapshot is loaded fully, like "after" below, so the two
	// sides of the system task diff are loaded to the same depth. currentReceipt
	// only preloads one level (no item categories/tags/linked items, no custom
	// field definitions, linked items not yet filtered out), which would make
	// every update look like it changed those.
	err = recorder.CaptureBefore()
	if err != nil {
		recorder.RecordFailure(err)
		return models.Receipt{}, err
	}

	err = db.Transaction(func(tx *gorm.DB) error {
		repository.SetTransaction(tx)

		txErr := repository.BeforeUpdateReceipt(currentReceipt, updatedReceipt)
		if txErr != nil {
			return txErr
		}

		txErr = tx.Session(&gorm.Session{FullSaveAssociations: true}).Model(&currentReceipt).Updates(&updatedReceipt).Error
		if txErr != nil {
			return txErr
		}

		txErr = tx.Model(&currentReceipt).Association("Tags").Replace(&updatedReceipt.Tags)
		if txErr != nil {
			return txErr
		}

		txErr = tx.Model(&currentReceipt).Association("Categories").Replace(&updatedReceipt.Categories)
		if txErr != nil {
			return txErr
		}

		txErr = tx.Model(&currentReceipt).Association("ReceiptItems").Replace(&updatedReceipt.ReceiptItems)
		if txErr != nil {
			return txErr
		}

		txErr = tx.Model(&currentReceipt).Association("CustomFields").Replace(&updatedReceipt.CustomFields)
		if txErr != nil {
			return txErr
		}

		for _, item := range updatedReceipt.ReceiptItems {
			txErr = tx.Model(&item).Association("Categories").Replace(&item.Categories)
			if txErr != nil {
				return txErr
			}

			txErr = tx.Model(&item).Association("Tags").Replace(&item.Tags)
			if txErr != nil {
				return txErr
			}

			txErr = tx.Model(&item).Association("LinkedItems").Replace(&item.LinkedItems)
			if txErr != nil {
				return txErr
			}

			// Update categories and tags for linked items
			for _, linkedItem := range item.LinkedItems {
				txErr = tx.Model(&linkedItem).Association("Categories").Replace(&linkedItem.Categories)
				if txErr != nil {
					return txErr
				}

				txErr = tx.Model(&linkedItem).Association("Tags").Replace(&linkedItem.Tags)
				if txErr != nil {
					return txErr
				}
			}
		}

		err = repository.AfterReceiptUpdated(&updatedReceipt)
		if err != nil {
			return err
		}

		repository.ClearTransaction()
		return nil
	})
	if err != nil {
		recorder.RecordFailure(err)
		return models.Receipt{}, err
	}

	// Unlike the other recorded changes, an update that cannot be recorded
	// fails: the caller gets the error and a FAILED row says why.
	afterReceipts, err := recorder.RecordSuccess()
	if err != nil {
		recorder.RecordFailure(err)
		return models.Receipt{}, err
	}

	return afterReceipts[receiptId], nil
}

// TODO: Delete categories/tags here associated with items before deleting the items mkay
func (repository ReceiptRepository) AfterReceiptUpdated(updatedReceipt *models.Receipt) error {
	db := repository.GetDB()

	// TODO: Move this  to a scheduled job
	// Clean up junction tables for orphaned items
	orphanedItemsSubquery := db.Table("items").Select("id").Where("receipt_id IS NULL")

	// Clean up item_linked_items junction table - remove associations where either side is orphaned
	err := db.Table("item_linked_items").Where("item_id IN (?) OR linked_item_id IN (?)",
		orphanedItemsSubquery,
		orphanedItemsSubquery,
	).Delete(&struct{}{}).Error
	if err != nil {
		return err
	}

	// Clean up item_categories junction table
	err = db.Table("item_categories").Where("item_id IN (?)",
		orphanedItemsSubquery,
	).Delete(&struct{}{}).Error
	if err != nil {
		return err
	}

	// Clean up item_tags junction table
	err = db.Table("item_tags").Where("item_id IN (?)",
		orphanedItemsSubquery,
	).Delete(&struct{}{}).Error
	if err != nil {
		return err
	}

	// TODO: Move this  to a scheduled job
	// Delete the orphaned items themselves
	err = db.Where("receipt_id IS NULL").Delete(&models.Item{}).Error
	if err != nil {
		return err
	}

	if updatedReceipt.ID > 0 && updatedReceipt.Status == models.RESOLVED && updatedReceipt.ResolvedDate == nil {
		now := time.Now().UTC()
		err = db.Table("receipts").Where("id = ?", updatedReceipt.ID).Update("resolved_date", now).Error
	} else if updatedReceipt.ID > 0 && updatedReceipt.Status != models.RESOLVED && updatedReceipt.ResolvedDate != nil {
		err = db.Table("receipts").Where("id = ?", updatedReceipt.ID).Update("resolved_date", nil).Error
	}
	if err != nil {
		return err
	}

	// RESOLVED and DECLINED are both terminal: the receipt is done being argued about, so its
	// items are settled and stop counting toward what members owe each other. Only RESOLVED
	// stamps resolved_date above — a decline is not a resolution, and reports expose that column.
	if (updatedReceipt.Status == models.RESOLVED || updatedReceipt.Status == models.DECLINED) && updatedReceipt.ID > 0 {
		err := repository.UpdateItemsToStatus(updatedReceipt, models.ITEM_RESOLVED)
		if err != nil {
			return err
		}
	}

	if updatedReceipt.Status == models.DRAFT && updatedReceipt.ID > 0 {
		err := repository.UpdateItemsToStatus(updatedReceipt, models.ITEM_DRAFT)
		if err != nil {
			return err
		}
	}

	return nil
}

func (repository ReceiptRepository) UpdateItemsToStatus(receipt *models.Receipt, status models.ItemStatus) error {
	db := repository.GetDB()
	var items []models.Item
	var itemIdsToUpdate []uint

	err := db.Table("items").Where("receipt_id = ?", receipt.ID).Find(&items).Error
	if err != nil {
		return err
	}

	for _, item := range items {
		if item.Status != status {
			itemIdsToUpdate = append(itemIdsToUpdate, item.ID)
		}
	}

	if len(itemIdsToUpdate) > 0 {
		err := db.Table("items").Where("id IN ?", itemIdsToUpdate).UpdateColumn("status", status).Error
		if err != nil {
			return err
		}
	}

	return nil
}

func (repository ReceiptRepository) CreateReceipt(
	command commands.UpsertReceiptCommand,
	createdByUserID uint,
	createSystemTask bool,
) (models.Receipt, error) {
	db := repository.GetDB()
	notificationRepository := NewNotificationRepository(nil)
	receipt, err := command.ToReceipt()
	if err != nil {
		return models.Receipt{}, err
	}
	NormalizeReceiptCalendarDates(&receipt)
	NormalizeReceiptAmounts(&receipt, CurrencyHidesDecimalPlaces(repository.TX))

	if receipt.GroupId > 0 {
		receipt.CreatedBy = &createdByUserID
	}

	systemTask := commands.UpsertSystemTaskCommand{
		Type:                 models.RECEIPT_UPLOADED,
		AssociatedEntityType: models.RECEIPT,
		StartedAt:            time.Now(),
		Status:               models.SYSTEM_TASK_SUCCEEDED,
		RanByUserId:          &createdByUserID,
	}

	// Extract linked items before creating receipt
	type LinkedItemData struct {
		ParentItemIndex int
		LinkedItem      models.Item
	}
	var linkedItemsData []LinkedItemData

	for i := range receipt.ReceiptItems {
		if len(receipt.ReceiptItems[i].LinkedItems) > 0 {
			for _, linkedItem := range receipt.ReceiptItems[i].LinkedItems {
				linkedItemsData = append(linkedItemsData, LinkedItemData{
					ParentItemIndex: i,
					LinkedItem:      linkedItem,
				})
			}
			// Clear linked items from the receipt item for initial creation
			receipt.ReceiptItems[i].LinkedItems = []models.Item{}
		}
	}

	err = db.Transaction(func(tx *gorm.DB) error {
		repository.SetTransaction(tx)
		notificationRepository.SetTransaction(tx)

		// First nested transaction: Create receipt without linked items
		err := tx.Transaction(func(tx2 *gorm.DB) error {
			err := tx2.Model(models.Receipt{}).Select("*").Create(&receipt).Error
			if err != nil {
				return err
			}
			return nil
		})
		if err != nil {
			return err
		}

		// Second nested transaction: Handle linked items
		if len(linkedItemsData) > 0 {
			err = tx.Transaction(func(tx3 *gorm.DB) error {
				for _, linkedData := range linkedItemsData {
					// Set the receipt ID for the linked item
					linkedData.LinkedItem.ReceiptId = receipt.ID

					// Create the linked item
					err := tx3.Model(models.Item{}).Create(&linkedData.LinkedItem).Error
					if err != nil {
						return err
					}

					// Handle linked item's categories
					if len(linkedData.LinkedItem.Categories) > 0 {
						err = tx3.Model(&linkedData.LinkedItem).Association("Categories").Replace(&linkedData.LinkedItem.Categories)
						if err != nil {
							return err
						}
					}

					// Handle linked item's tags
					if len(linkedData.LinkedItem.Tags) > 0 {
						err = tx3.Model(&linkedData.LinkedItem).Association("Tags").Replace(&linkedData.LinkedItem.Tags)
						if err != nil {
							return err
						}
					}

					// Update the parent item's LinkedItems association
					parentItem := &receipt.ReceiptItems[linkedData.ParentItemIndex]
					err = tx3.Model(parentItem).Association("LinkedItems").Append(&linkedData.LinkedItem)
					if err != nil {
						return err
					}
				}
				return nil
			})
			if err != nil {
				return err
			}
		}

		var userIdsToOmit []interface{} = make([]interface{}, 1)
		userIdsToOmit = append(userIdsToOmit, *receipt.CreatedBy)

		notificationBody := fmt.Sprintf("The receipt: %s has been uploaded to the group %s. Check it out! %s", receipt.Name, BuildParamaterisedString("groupId", receipt.GroupId, "name", "string"), BuildParamaterisedString("receiptId", receipt.ID, "", "link"))
		err = notificationRepository.SendNotificationToGroup(receipt.GroupId, "Receipt Uploaded", notificationBody, models.NOTIFICATION_TYPE_NORMAL, userIdsToOmit)
		if err != nil {
			return err
		}

		err = repository.AfterReceiptUpdated(&receipt)
		if err != nil {
			return err
		}

		// Restore the DB/transaction this method was invoked with (captured as
		// `db` above) so the read-back below runs on the same connection that
		// created the receipt. Clearing to nil would fall back to a fresh pooled
		// connection which, when CreateReceipt runs inside an outer transaction
		// (e.g. QuickScan, email attachment ingest), cannot see the still
		// uncommitted receipt row and would return a zero-ID receipt.
		repository.SetTransaction(db)
		notificationRepository.ClearTransaction()
		return nil
	})
	// Only record the failure when this call owns the upload task. Quick scan and
	// email pass false because they record their own, failure included, as a child
	// of the task that ran them.
	if err != nil {
		if createSystemTask {
			createFailedUpdateSystemTask(systemTask, err)
		}
		return models.Receipt{}, err
	}

	fullyLoadedReceipt, err := repository.GetFullyLoadedReceiptById(utils.UintToString(receipt.ID))
	if err != nil {
		if createSystemTask {
			createFailedUpdateSystemTask(systemTask, err)
		}
		return models.Receipt{}, err
	}

	// GetFullyLoadedReceiptById uses Find, which returns an empty receipt (ID 0)
	// with no error when the row is not visible. Guard against that so callers get
	// a clear failure here instead of a downstream foreign key violation.
	if fullyLoadedReceipt.ID == 0 {
		err = fmt.Errorf("created receipt %s could not be reloaded", utils.UintToString(receipt.ID))
		if createSystemTask {
			createFailedUpdateSystemTask(systemTask, err)
		}
		return models.Receipt{}, err
	}

	if createSystemTask {
		endedAt := time.Now()
		systemTask.EndedAt = &endedAt
		systemTask.AssociatedEntityId = fullyLoadedReceipt.ID
		newReceiptString, err := fullyLoadedReceipt.ToString()
		if err != nil {
			return models.Receipt{}, err
		}

		systemTask.ReceiptId = &fullyLoadedReceipt.ID
		systemTask.GroupId = &fullyLoadedReceipt.GroupId
		systemTask.ResultDescription = newReceiptString

		systemTaskRepository := NewSystemTaskRepository(nil)
		_, err = systemTaskRepository.CreateSystemTask(systemTask)
		if err != nil {
			return models.Receipt{}, err
		}
	}

	return fullyLoadedReceipt, nil
}

func (repository ReceiptRepository) GetReceiptById(receiptId string) (models.Receipt, error) {
	db := GetDB()
	var receipt models.Receipt
	err := db.Model(models.Receipt{}).Where("id = ?", receiptId).First(&receipt).Debug().Error
	if err != nil {
		return models.Receipt{}, err
	}

	return receipt, nil
}

// PaidByAllowedResolver returns the paid_by_user_id values a user may see in a
// group, and whether they are unrestricted (see every payer). It lets the receipt
// repository apply the role-based "paid by" visibility filter without importing
// the service layer that resolves grants. Pass a nil resolver to
// GetPagedReceiptsByGroupId to skip paid-by filtering entirely (internal/system
// callers).
type PaidByAllowedResolver func(groupId uint) (allowedUserIds []uint, unrestricted bool, err error)

// CommentAuthorVisibilityResolver returns the comment authors a user may see in a
// group under member isolation, or unrestricted == true (see every author). It is
// what keeps a sort by first comment from ordering receipts by a comment the
// caller is never shown. Pass nil to GetPagedReceiptsByGroupId to skip it
// (internal/system callers), exactly like a nil PaidByAllowedResolver.
type CommentAuthorVisibilityResolver func(groupId uint) (visibleUserIds []uint, unrestricted bool, err error)

// GroupReadableResolver reports whether a user may read receipts in a group.
// It lets the receipt repository gate the synthetic "All group" expansion by the
// caller's per-group permission without importing the service layer — each caller
// supplies a closure bound to the permission its direct single-group path
// requires. Pass nil to GetPagedReceiptsByGroupId to skip the gate
// (internal/system callers), exactly like a nil PaidByAllowedResolver.
type GroupReadableResolver func(groupId uint) (bool, error)

// CategoryTagVisibility is one group's resolved category/tag grant sets. An
// *Unrestricted flag (with a nil/empty set) means "see every id of that resource
// in this group" and folds in the app-level catalog bypass.
type CategoryTagVisibility struct {
	CategoryAllowed      map[uint]struct{}
	CategoryUnrestricted bool
	TagAllowed           map[uint]struct{}
	TagUnrestricted      bool
}

// CategoryTagVisibilityResolver returns a group's category/tag visibility. It is
// used to narrow a category/tag FILTER per group in the All-group view, so a
// filter on an id only matches receipts in groups where that id is visible to the
// caller. Pass nil to GetPagedReceiptsByGroupId to skip per-group filter narrowing
// (internal/system callers), exactly like a nil PaidByAllowedResolver.
type CategoryTagVisibilityResolver func(groupId uint) (CategoryTagVisibility, error)

func (repository ReceiptRepository) GetPagedReceiptsByGroupId(
	userId uint,
	groupId string,
	pagedRequest commands.ReceiptPagedRequestCommand,
	associations []string,
	paidByResolver PaidByAllowedResolver,
	commentAuthorResolver CommentAuthorVisibilityResolver,
	readableResolver GroupReadableResolver,
	categoryTagResolver CategoryTagVisibilityResolver,
) ([]models.Receipt, int64, error) {
	var receipts []models.Receipt
	var count int64

	uintGroupId, err := utils.StringToUint(groupId)
	if err != nil {
		return nil, 0, err
	}
	groupRepository := NewGroupRepository(nil)
	isAllGroup, err := groupRepository.IsAllGroup(uintGroupId)
	if err != nil {
		return nil, 0, err
	}

	// The All-group read gate and the per-group category/tag narrowing must move
	// as a pair: readableResolver drops groups the caller can't read, and
	// categoryTagResolver scopes the category/tag filter per group. Supplying
	// only one silently reopens a cross-group leak — a readable resolver without
	// the category/tag one lets a category/tag filter fall through to
	// BuildGormFilterQuery's flat, group-unscoped subquery (matching restricted
	// ids across groups), and the reverse expands the read set to groups the
	// caller can't read. Fail closed and loud so a half-wired caller trips here
	// instead of leaking. Single-group reads pass neither (both nil is allowed).
	if isAllGroup && (readableResolver == nil) != (categoryTagResolver == nil) {
		return nil, 0, errors.New("all-group read requires both readable and category/tag resolvers")
	}

	// For the All-group view, apply the per-group category/tag FILTER as a
	// disjunction below instead of the flat, group-unscoped subquery
	// BuildGormFilterQuery emits — otherwise a caller could filter by a category
	// id they can't see in a group and still match that group's receipts. Build
	// the base filter WITHOUT the category/tag terms in that case (on a copy, so
	// the caller's command is untouched); the real per-group narrowing is added
	// after the group scope.
	perGroupCatTag := isAllGroup && categoryTagResolver != nil
	filterForBuild := pagedRequest
	if perGroupCatTag {
		filterForBuild.Filter.Categories = commands.PagedRequestField{}
		filterForBuild.Filter.Tags = commands.PagedRequestField{}
	}

	// Apply filter
	query, err := repository.BuildGormFilterQuery(filterForBuild)
	if err != nil {
		return nil, 0, err
	}

	// Filter receipts by group
	var memberGroupIds []uint
	if isAllGroup {
		groupMemberRepository := NewGroupMemberRepository(nil)
		memberGroupIds, err = groupMemberRepository.GetGroupIdsByUserId(utils.UintToString(userId))
		if err != nil {
			return nil, 0, err
		}

		// Gate the All-group expansion by the caller's per-group read permission.
		// The All group is a real membership where the caller holds an
		// unrestricted role, so without this a member could read receipts in every
		// group they belong to — including groups whose role denies receipt read.
		if readableResolver != nil {
			readable := make([]uint, 0, len(memberGroupIds))
			for _, gid := range memberGroupIds {
				ok, resolveErr := readableResolver(gid)
				if resolveErr != nil {
					return nil, 0, resolveErr
				}
				if ok {
					readable = append(readable, gid)
				}
			}
			memberGroupIds = readable
		}

		query = query.Where("group_id IN ?", memberGroupIds)
	} else {
		query = query.Where("group_id = ?", groupId)
	}

	// Apply role-based "paid by" visibility, AND-ed with the group scope above and
	// BEFORE the count below so totalCount matches the rows actually returned (a
	// post-fetch filter would corrupt pagination).
	if paidByResolver != nil {
		query, err = repository.applyPaidByVisibility(query, uintGroupId, isAllGroup, memberGroupIds, paidByResolver)
		if err != nil {
			return nil, 0, err
		}
	}

	// Apply the per-group category/tag filter disjunction for the All-group view
	// (see perGroupCatTag above). AND-ed before the count so pagination/totalCount
	// stay correct, exactly like the paid-by disjunction.
	if perGroupCatTag {
		query, err = repository.applyAllGroupCategoryTagFilter(query, memberGroupIds, pagedRequest.Filter, categoryTagResolver)
		if err != nil {
			return nil, 0, err
		}
	}

	// Set order by
	if len(pagedRequest.OrderBy) == 0 {
		pagedRequest.OrderBy = constants.DEFAULT_RECEIPT_ORDER_BY
	}

	if !commands.IsValidSortDirection(pagedRequest.SortDirection) {
		return nil, 0, errors.New("untrusted value " + pagedRequest.OrderBy + " " + string(pagedRequest.SortDirection))
	}

	if customFieldId, isCustomField := receiptsource.ParseCustomFieldKey(pagedRequest.OrderBy); isCustomField {
		query, err = repository.orderByCustomField(query, customFieldId, pagedRequest.SortDirection)
		if err != nil {
			return nil, 0, err
		}
	} else if pagedRequest.OrderBy == constants.FIRST_COMMENT_ORDER_BY {
		groupIds := []uint{uintGroupId}
		if isAllGroup {
			groupIds = memberGroupIds
		}
		query, err = repository.orderByFirstComment(query, groupIds, commentAuthorResolver, pagedRequest.SortDirection)
		if err != nil {
			return nil, 0, err
		}
	} else if repository.isTrustedValue(pagedRequest) {
		orderBy := pagedRequest.OrderBy
		query = query.Order(orderBy + " " + string(pagedRequest.SortDirection))
	} else {
		return nil, 0, errors.New("untrusted value " + pagedRequest.OrderBy + " " + string(pagedRequest.SortDirection))
	}

	err = query.Count(&count).Error
	if err != nil {
		return nil, 0, err
	}

	query = query.Preload("Categories").Preload("Tags")

	if pagedRequest.PageSize > 0 && pagedRequest.Page > 0 {
		query = query.Scopes(repository.Paginate(pagedRequest.Page, pagedRequest.PageSize))
	}

	if associations != nil && len(associations) > 0 {
		for _, association := range associations {
			query = query.Preload(association)
		}
	}

	// Run Query
	err = query.Find(&receipts).Error
	if err != nil {
		return nil, 0, err
	}

	return receipts, count, nil
}

// applyPaidByVisibility narrows query to the receipts a user may see by the
// "paid by" user, using resolver to look up each group's allowed set. For a
// single group it adds a simple paid_by_user_id IN (...) constraint; for the
// all-group view it builds a per-group disjunction so each group applies its own
// allowed set (a member may hold a different group role per group). The whole
// disjunction is AND-ed onto query, preserving the existing group scope and
// keeping the row count correct.
func (repository ReceiptRepository) applyPaidByVisibility(
	query *gorm.DB,
	uintGroupId uint,
	isAllGroup bool,
	memberGroupIds []uint,
	resolver PaidByAllowedResolver,
) (*gorm.DB, error) {
	if !isAllGroup {
		allowed, unrestricted, err := resolver(uintGroupId)
		if err != nil {
			return nil, err
		}
		if unrestricted {
			return query, nil
		}
		return query.Where("paid_by_user_id IN ?", paidByInValues(allowed)), nil
	}

	return repository.ApplyPaidByDisjunction(query, memberGroupIds, resolver)
}

// ApplyPaidByDisjunction AND-s a per-group "paid by" visibility disjunction onto
// query across memberGroupIds: each group contributes either `group_id = G`
// (unrestricted) or `(group_id = G AND paid_by_user_id IN (allowed))`, OR-ed
// together. It is shared by the all-group paged read and by search — both scope
// receipts to a member's groups and must apply each group's own paid-by role in
// SQL, BEFORE any LIMIT, so visible rows are not lost to a pre-filter row cap.
func (repository ReceiptRepository) ApplyPaidByDisjunction(
	query *gorm.DB,
	memberGroupIds []uint,
	resolver PaidByAllowedResolver,
) (*gorm.DB, error) {
	// memberGroupIds is the caller's member groups. With none, there is nothing to
	// see — fail closed explicitly rather than leave the (empty) disjunction as a
	// silent no-op that adds no predicate, mirroring the single-group IN (0) guard.
	if len(memberGroupIds) == 0 {
		return query.Where("1 = 0"), nil
	}

	disjunction := repository.GetDB().Session(&gorm.Session{NewDB: true})
	for _, groupId := range memberGroupIds {
		allowed, unrestricted, err := resolver(groupId)
		if err != nil {
			return nil, err
		}
		if unrestricted {
			disjunction = disjunction.Or("group_id = ?", groupId)
		} else {
			groupCondition := repository.GetDB().Session(&gorm.Session{NewDB: true}).
				Where("group_id = ?", groupId).
				Where("paid_by_user_id IN ?", paidByInValues(allowed))
			disjunction = disjunction.Or(groupCondition)
		}
	}

	return query.Where(disjunction), nil
}

// paidByInValues guards the IN clause against an empty restricted set: paid-by
// user ids start at 1, so 0 matches no receipt, yielding "see nothing" rather
// than a malformed IN (). A restricted role normally always has at least one id
// (a grant or the resolved self id), but a role whose only granted user was
// deleted lands here.
func paidByInValues(allowedUserIds []uint) []uint {
	if len(allowedUserIds) == 0 {
		return []uint{0}
	}
	return allowedUserIds
}

// applyAllGroupCategoryTagFilter AND-s per-group category/tag filter disjunctions
// onto query for the all-group view, so a filter on a category/tag id matches
// receipts only in the groups where that id is visible to the caller. It is a
// no-op when no CONTAINS category/tag filter is supplied (the plain group scope
// then stands). Mirrors ApplyPaidByDisjunction and is AND-ed before the count so
// totalCount/pagination stay correct.
func (repository ReceiptRepository) applyAllGroupCategoryTagFilter(
	query *gorm.DB,
	memberGroupIds []uint,
	filter commands.ReceiptPagedRequestFilter,
	resolver CategoryTagVisibilityResolver,
) (*gorm.DB, error) {
	categoryIds := containsFilterIds(filter.Categories)
	tagIds := containsFilterIds(filter.Tags)
	if len(categoryIds) == 0 && len(tagIds) == 0 {
		return query, nil
	}
	if len(memberGroupIds) == 0 {
		return query.Where("1 = 0"), nil
	}

	// Resolve each group's visibility at most once (shared across category + tag).
	vis := make(map[uint]CategoryTagVisibility, len(memberGroupIds))
	for _, gid := range memberGroupIds {
		v, err := resolver(gid)
		if err != nil {
			return nil, err
		}
		vis[gid] = v
	}

	if len(categoryIds) > 0 {
		query = query.Where(repository.resourceFilterDisjunction(
			memberGroupIds, categoryIds, "receipt_categories", "category_id", vis,
			func(v CategoryTagVisibility) (map[uint]struct{}, bool) {
				return v.CategoryAllowed, v.CategoryUnrestricted
			}))
	}
	if len(tagIds) > 0 {
		query = query.Where(repository.resourceFilterDisjunction(
			memberGroupIds, tagIds, "receipt_tags", "tag_id", vis,
			func(v CategoryTagVisibility) (map[uint]struct{}, bool) {
				return v.TagAllowed, v.TagUnrestricted
			}))
	}
	return query, nil
}

// resourceFilterDisjunction builds an OR-of-branches, one per member group: a
// receipt in group G matches only via the requested ids that are visible to the
// caller in G. A group where none of the requested ids are visible contributes
// `group_id = G AND 1 = 0` (no rows) — this is what closes the "filter probe" on
// a restricted category/tag.
func (repository ReceiptRepository) resourceFilterDisjunction(
	memberGroupIds []uint,
	requestedIds []uint,
	joinTable string,
	idColumn string,
	vis map[uint]CategoryTagVisibility,
	pick func(CategoryTagVisibility) (map[uint]struct{}, bool),
) *gorm.DB {
	disjunction := repository.GetDB().Session(&gorm.Session{NewDB: true})
	for _, gid := range memberGroupIds {
		allowed, unrestricted := pick(vis[gid])
		branch := repository.GetDB().Session(&gorm.Session{NewDB: true}).Where("group_id = ?", gid)

		effective := requestedIds
		if !unrestricted {
			effective = intersectIds(requestedIds, allowed)
		}
		if len(effective) == 0 {
			branch = branch.Where("1 = 0")
		} else {
			sub := repository.GetDB().Session(&gorm.Session{NewDB: true}).
				Table(joinTable).Select("receipt_id").
				Where(idColumn+" IN ?", effective)
			branch = branch.Where("id IN (?)", sub)
		}
		disjunction = disjunction.Or(branch)
	}
	return disjunction
}

// containsFilterIds returns a CONTAINS filter field's ids as uint, or nil when the
// field is unset or is not a non-empty CONTAINS list.
func containsFilterIds(field commands.PagedRequestField) []uint {
	if field.Operation != commands.CONTAINS || field.Value == nil {
		return nil
	}
	values, ok := field.Value.([]interface{})
	if !ok || len(values) == 0 {
		return nil
	}
	out := make([]uint, 0, len(values))
	for _, v := range values {
		if id, ok := utils.FilterValueToUint(v); ok {
			out = append(out, id)
		}
	}
	return out
}

func intersectIds(requested []uint, allowed map[uint]struct{}) []uint {
	out := make([]uint, 0, len(requested))
	for _, id := range requested {
		if _, ok := allowed[id]; ok {
			out = append(out, id)
		}
	}
	return out
}

func (repository ReceiptRepository) BuildGormFilterQuery(pagedRequest commands.ReceiptPagedRequestCommand) (*gorm.DB, error) {
	query := repository.GetDB().Model(models.Receipt{})
	// Name
	if pagedRequest.Filter.Name.Value != nil {
		name := pagedRequest.Filter.Name.Value.(string)
		if len(name) > 0 {
			query = repository.BuildFilterQuery(query, name, pagedRequest.Filter.Name.Operation, "name", false)
		}
	}

	// The three dates are compared as whole calendar days. A receipt's Date is a
	// calendar day stored as midnight UTC, so its days are UTC days; Resolved
	// Date and Added At are instants, so theirs are the app zone's. "Today" for
	// WITHIN_CURRENT_MONTH is always the app zone's. See BuildDayFilterQuery.
	appLocation := repository.AppLocation()

	// Date
	query = repository.BuildDayFilterQuery(
		query,
		pagedRequest.Filter.Date.Value,
		pagedRequest.Filter.Date.Operation,
		"date",
		time.UTC,
		appLocation,
	)

	// Paid By
	if pagedRequest.Filter.PaidBy.Value != nil {
		paidBy := pagedRequest.Filter.PaidBy.Value.([]interface{})
		if len(paidBy) > 0 {
			query = repository.BuildFilterQuery(query, paidBy, pagedRequest.Filter.PaidBy.Operation, "paid_by_user_id", true)
		}
	}

	// Categories
	if pagedRequest.Filter.Categories.Value != nil {
		categories := pagedRequest.Filter.Categories.Value.([]interface{})
		if len(categories) > 0 {
			if pagedRequest.Filter.Categories.Operation == commands.CONTAINS {
				query = query.Where("id IN (?)", db.Table("receipt_categories").Select("receipt_id").Where("category_id IN ?", categories))
			}
		}

	}

	// Tags
	if pagedRequest.Filter.Tags.Value != nil {
		tags := pagedRequest.Filter.Tags.Value.([]interface{})
		if len(tags) > 0 {
			if pagedRequest.Filter.Tags.Operation == commands.CONTAINS {
				query = query.Where("id IN (?)", db.Table("receipt_tags").Select("receipt_id").Where("tag_id IN ?", tags))
			}
		}
	}

	// Amount
	if pagedRequest.Filter.Amount.Value != nil {
		var amount interface{}
		if pagedRequest.Filter.Amount.Operation == commands.BETWEEN {
			amount = pagedRequest.Filter.Amount.Value.([]interface{})
		} else {
			amount = pagedRequest.Filter.Amount.Value.(float64)
		}
		query = repository.BuildFilterQuery(
			query,
			amount,
			pagedRequest.Filter.Amount.Operation,
			"amount", pagedRequest.Filter.Amount.Operation == commands.BETWEEN,
		)
	}

	// Status
	if pagedRequest.Filter.Status.Value != nil {
		status := pagedRequest.Filter.Status.Value.([]interface{})
		if len(status) > 0 {
			query = repository.BuildFilterQuery(query, status, pagedRequest.Filter.Status.Operation, "status", true)
		}
	}

	// Group
	if pagedRequest.Filter.Group.Value != nil {
		groups := pagedRequest.Filter.Group.Value.([]interface{})
		if len(groups) > 0 {
			query = repository.BuildFilterQuery(query, groups, pagedRequest.Filter.Group.Operation, "group_id", true)
		}
	}

	// Resolved Date
	query = repository.BuildDayFilterQuery(
		query,
		pagedRequest.Filter.ResolvedDate.Value,
		pagedRequest.Filter.ResolvedDate.Operation,
		"resolved_date",
		appLocation,
		appLocation,
	)

	// Added At
	query = repository.BuildDayFilterQuery(
		query,
		pagedRequest.Filter.CreatedAt.Value,
		pagedRequest.Filter.CreatedAt.Operation,
		"created_at",
		appLocation,
		appLocation,
	)

	// Custom fields. Added here, with the rest of the filter, so they land before
	// the group scope, paid-by visibility and the count.
	query, err := repository.applyCustomFieldFilters(query, pagedRequest.Filter.CustomFields, appLocation)
	if err != nil {
		return nil, err
	}

	return query, nil
}

// customFieldSortExpressions returns, for a custom field's type, the expression a
// value row is sorted by and the column that must be non-null for the row to
// count. They differ only for CURRENCY.
//
// CurrencyValue is a *decimal.Decimal with no gorm type tag, and gorm types an
// untagged driver.Valuer by what Value() returns - a string for decimal - so
// currency_value is a text column and a bare sort on it is lexicographic
// ("100" < "20"). CAST(x AS DECIMAL(20,6)) fixes that and is portable: MySQL and
// Postgres take DECIMAL(p,s) directly, and SQLite gives that type name NUMERIC
// affinity. Retyping the column would remove the cast, but that is a migration
// over existing data and belongs in its own change (see api/CLAUDE.md).
func customFieldSortExpressions(customFieldType models.CustomFieldType) (sortExpression string, notNullColumn string, ok bool) {
	// Every column is table-qualified: a SELECT joins custom_field_options, which
	// carries a custom_field_id of its own.
	switch customFieldType {
	case models.TEXT:
		return "custom_field_values.string_value", "custom_field_values.string_value", true
	case models.DATE:
		return "custom_field_values.date_value", "custom_field_values.date_value", true
	case models.BOOLEAN:
		return "custom_field_values.boolean_value", "custom_field_values.boolean_value", true
	case models.CURRENCY:
		return "CAST(custom_field_values.currency_value AS DECIMAL(20,6))", "custom_field_values.currency_value", true
	case models.SELECT:
		// A select stores an option id; readers see the option's text.
		return "custom_field_options.value", "custom_field_values.select_value", true
	}

	return "", "", false
}

// defaultReceiptOrder is the ordering a custom-field sort falls back to when the
// field cannot be sorted on at all.
//
// It carries the same receipts.id tiebreaker as the custom-field path, and for
// the same reason: created_at is not unique - receipts imported or created in one
// batch share a timestamp - and without a unique last term LIMIT/OFFSET paging
// repeats and skips rows between pages. BaseRepository.Sort supplies the column
// and direction; both clauses are column-based, so gorm appends the tiebreaker
// rather than replacing the clause (unlike the expression form below).
func (repository ReceiptRepository) defaultReceiptOrder(
	query *gorm.DB,
	sortDirection commands.SortDirection,
) *gorm.DB {
	return repository.Sort(query, constants.DEFAULT_RECEIPT_ORDER_BY, sortDirection).
		Order(clause.OrderByColumn{
			Column: clause.Column{Table: "receipts", Name: "id"},
			Desc:   true,
		})
}

// orderByCustomField orders query by a receipt's value for one custom field.
//
// The value is read with a correlated subquery rather than a join: nothing stops
// a receipt holding several values for one field (custom_field_values carries no
// unique index on receipt_id + custom_field_id), and a join would multiply the
// receipt rows, corrupting both the total count and pagination.
//
// Which of several values wins matches the reporting engine
// (receiptsource.addCustomFields): the lowest id among the values that actually
// resolve, so an empty low-id row cannot hide a real one. That is what the
// IS NOT NULL clause is for, and why a SELECT joins its options rather than
// left-joining them - an option id that no longer resolves is skipped, not
// preferred.
//
// A field that no longer exists sorts by the default column instead of erroring:
// clients persist their sort, and a deleted custom field must not make every
// subsequent list load fail.
func (repository ReceiptRepository) orderByCustomField(
	query *gorm.DB,
	customFieldId uint,
	sortDirection commands.SortDirection,
) (*gorm.DB, error) {
	customFieldRepository := NewCustomFieldRepository(repository.TX)
	customFields, err := customFieldRepository.GetCustomFieldsByIds([]uint{customFieldId})
	if err != nil {
		return nil, err
	}

	if len(customFields) == 0 {
		return repository.defaultReceiptOrder(query, sortDirection), nil
	}

	candidates, ok := repository.customFieldValueCandidates(customFieldId, customFields[0].Type)
	if !ok {
		return repository.defaultReceiptOrder(query, sortDirection), nil
	}
	sortExpression, _, _ := customFieldSortExpressions(customFields[0].Type)

	valueQuery := candidates.
		Select(sortExpression).
		Order("custom_field_values.id").
		Limit(1)

	return repository.orderBySubquery(query, valueQuery, sortDirection), nil
}

// customFieldValueCandidates returns the value rows that can stand for the
// outer receipts row's value of one custom field, as a correlated query on
// custom_field_values. The lowest id among them is THE value: the sort takes it
// with ORDER BY id LIMIT 1, the custom field filter with MIN(id), and the
// reporting engine (receiptsource.addCustomFields) the same way, so the three
// can never disagree about a receipt holding several values for one field.
//
// A row is a candidate only if it actually resolves: its typed column is set,
// and for a SELECT its option exists and belongs to this field - receiptsource
// resolves an option by (field, option), so an option of another field is no
// value there either. ok is false for a type that has no value column.
//
// Every call returns a fresh chain; a gorm chain is mutated in place, so two
// queries must never be derived from one.
func (repository ReceiptRepository) customFieldValueCandidates(
	customFieldId uint,
	customFieldType models.CustomFieldType,
) (*gorm.DB, bool) {
	_, notNullColumn, ok := customFieldSortExpressions(customFieldType)
	if !ok {
		return nil, false
	}

	candidates := repository.GetDB().
		Model(&models.CustomFieldValue{}).
		Where("custom_field_values.receipt_id = receipts.id").
		Where("custom_field_values.custom_field_id = ?", customFieldId).
		Where(notNullColumn + " IS NOT NULL")

	if customFieldType == models.SELECT {
		candidates = candidates.Joins(
			"JOIN custom_field_options ON custom_field_options.id = custom_field_values.select_value" +
				" AND custom_field_options.custom_field_id = custom_field_values.custom_field_id",
		)
	}

	return candidates, true
}

// orderByFirstComment orders query by the text of each receipt's first comment
// (firstCommentOrder), read with a correlated subquery for the same reason
// orderByCustomField uses one: a receipt has many comments, and a join would
// multiply its rows and corrupt the count and pagination.
//
// Only a comment the caller may see is a candidate. Member isolation drops a
// comment by an author the caller cannot see from every response, so sorting on
// it would order the table by text that is never shown - and would leak it, one
// comparison at a time. groupIds is the set of groups the query spans (one, or
// the caller's member groups for the All group), so each receipt is judged by its
// own group's visibility.
func (repository ReceiptRepository) orderByFirstComment(
	query *gorm.DB,
	groupIds []uint,
	resolver CommentAuthorVisibilityResolver,
	sortDirection commands.SortDirection,
) (*gorm.DB, error) {
	commentQuery := repository.GetDB().
		Model(&models.Comment{}).
		Select("comments.comment").
		Where("comments.receipt_id = receipts.id").
		Order(firstCommentOrder).
		Limit(1)

	visibility, err := repository.commentAuthorVisibility(groupIds, resolver)
	if err != nil {
		return nil, err
	}
	if visibility != nil {
		commentQuery = commentQuery.Where(visibility)
	}

	return repository.orderBySubquery(query, commentQuery, sortDirection), nil
}

// commentAuthorVisibility builds the predicate restricting a first-comment
// subquery to authors the caller may see, as a per-group disjunction on the outer
// receipt's group mirroring SystemTaskRepository.applyActivityVisibilityDisjunction:
// an unrestricted group contributes `receipts.group_id = G`, a restricted one
// `receipts.group_id = G AND (comments.user_id IS NULL OR comments.user_id IN (visible))`.
// A comment with no author names no one, so it stays visible - as it does in
// PermissionService's filterComments. Returns nil, adding no predicate at all, when
// there is no resolver or no group restricts the caller, which is every
// non-isolated install.
func (repository ReceiptRepository) commentAuthorVisibility(
	groupIds []uint,
	resolver CommentAuthorVisibilityResolver,
) (*gorm.DB, error) {
	if resolver == nil {
		return nil, nil
	}

	disjunction := repository.GetDB().Session(&gorm.Session{NewDB: true})
	restricted := false
	for _, groupId := range groupIds {
		visibleIds, unrestricted, err := resolver(groupId)
		if err != nil {
			return nil, err
		}
		if unrestricted {
			disjunction = disjunction.Or("receipts.group_id = ?", groupId)
			continue
		}

		restricted = true
		groupCondition := repository.GetDB().Session(&gorm.Session{NewDB: true}).
			Where("receipts.group_id = ?", groupId).
			// User ids start at 1, so paidByInValues' IN (0) guard applies unchanged.
			Where("(comments.user_id IS NULL OR comments.user_id IN ?)", paidByInValues(visibleIds))
		disjunction = disjunction.Or(groupCondition)
	}

	if !restricted {
		return nil, nil
	}
	return disjunction, nil
}

// orderBySubquery orders query by the value valueQuery - a correlated subquery
// against the outer receipts row - yields for each receipt.
//
// The direction and the tiebreaker have to live in this one expression.
// clause.OrderBy builds its Expression *instead of* its Columns and Desc, and
// a second Order() call would silently replace this clause rather than append
// to it. The tiebreaker is not cosmetic: a boolean or select field has a
// handful of distinct values, many receipts have no comment at all, and
// without a unique last term LIMIT/OFFSET paging repeats and skips rows between
// pages.
//
// Because Columns and Desc are unavailable here, this is the one ordering path
// that cannot delegate to BaseRepository.Sort. The keyword is therefore chosen
// from literals rather than built from sortDirection, so the caller's string
// never reaches the SQL even if a future call site skips IsValidSortDirection.
func (repository ReceiptRepository) orderBySubquery(
	query *gorm.DB,
	valueQuery *gorm.DB,
	sortDirection commands.SortDirection,
) *gorm.DB {
	direction := "ASC"
	if sortDirection == commands.DESCENDING {
		direction = "DESC"
	}

	return query.Order(clause.OrderBy{Expression: clause.Expr{
		SQL:  "(?) " + direction + ", receipts.id DESC",
		Vars: []any{valueQuery},
	}})
}

func (repository ReceiptRepository) isTrustedValue(pagedRequest commands.ReceiptPagedRequestCommand) bool {
	orderByTrusted := []interface{}{"date", "name", "paid_by_user_id", "amount", "categories", "tags", "status", "resolved_date", "created_at"}
	directionTrusted := commands.GetValidSortDirections()

	isOrderByTrusted := utils.Contains(orderByTrusted, pagedRequest.OrderBy)
	isDirectionTrusted := utils.Contains(directionTrusted, pagedRequest.SortDirection)

	return isOrderByTrusted && isDirectionTrusted
}

func (repository ReceiptRepository) GetReceiptGroupIdByReceiptId(id string) (uint, error) {
	db := repository.GetDB()
	var receipt models.Receipt

	err := db.Model(models.Receipt{}).Where("id = ?", id).Select("group_id").Find(&receipt).Error
	if err != nil {
		return 0, err
	}

	return receipt.GroupId, nil
}

// GetReceiptForAuthorization loads only the fields needed to authorize a receipt
// read (id, group_id, paid_by_user_id). It uses First, so a missing row returns
// gorm.ErrRecordNotFound — letting callers authorize (and detect not-found)
// before paying to preload the full receipt's associations.
func (repository ReceiptRepository) GetReceiptForAuthorization(id string) (models.Receipt, error) {
	db := repository.GetDB()
	var receipt models.Receipt

	err := db.Model(models.Receipt{}).
		Where("id = ?", id).
		Select("id", "group_id", "paid_by_user_id").
		First(&receipt).Error
	if err != nil {
		return models.Receipt{}, err
	}

	return receipt, nil
}

// GetReceiptsForAuthorization is the batched form of GetReceiptForAuthorization.
// Ids that match no receipt are simply absent from the result.
func (repository ReceiptRepository) GetReceiptsForAuthorization(ids []uint) ([]models.Receipt, error) {
	db := repository.GetDB()
	var receipts []models.Receipt

	err := db.Model(models.Receipt{}).
		Where("id IN ?", ids).
		Select("id", "group_id", "paid_by_user_id").
		Find(&receipts).Error
	if err != nil {
		return nil, err
	}

	return receipts, nil
}

func (repository ReceiptRepository) FilterLinkedItemsFromReceiptItems(receipt *models.Receipt) {
	if len(receipt.ReceiptItems) == 0 {
		return
	}

	// Collect all linked item IDs
	linkedItemIds := make(map[uint]bool)
	for _, item := range receipt.ReceiptItems {
		for _, linkedItem := range item.LinkedItems {
			linkedItemIds[linkedItem.ID] = true
		}
	}

	// Filter out linked items from ReceiptItems
	var filteredItems []models.Item
	for _, item := range receipt.ReceiptItems {
		if !linkedItemIds[item.ID] {
			filteredItems = append(filteredItems, item)
		}
	}

	receipt.ReceiptItems = filteredItems
}

// fullyLoadedReceiptQuery is the one definition of a fully loaded receipt,
// shared by the single and batch loaders so their depth cannot drift: the
// RECEIPT_UPDATED snapshots and the receipt history compare copies made by
// both. Callers filter out linked items afterwards.
func (repository ReceiptRepository) fullyLoadedReceiptQuery() *gorm.DB {
	query := repository.GetDB().Model(models.Receipt{}).Preload(clause.Associations)

	for _, association := range constants.FULL_RECEIPT_ASSOCIATIONS {
		query = query.Preload(association)
	}

	return query
}

func (repository ReceiptRepository) GetFullyLoadedReceiptById(id string) (models.Receipt, error) {
	var receipt models.Receipt

	err := repository.fullyLoadedReceiptQuery().Where("id = ?", id).Find(&receipt).Error
	if err != nil {
		return models.Receipt{}, err
	}

	repository.FilterLinkedItemsFromReceiptItems(&receipt)

	return receipt, nil
}

// GetFullyLoadedReceiptsByIds is the batch form of GetFullyLoadedReceiptById,
// loaded to the same depth in one set of queries, ordered by id. Ids that match
// no receipt are simply absent from the result.
func (repository ReceiptRepository) GetFullyLoadedReceiptsByIds(ids []uint) ([]models.Receipt, error) {
	receipts := make([]models.Receipt, 0, len(ids))
	if len(ids) == 0 {
		return receipts, nil
	}

	err := repository.fullyLoadedReceiptQuery().Where("id IN ?", ids).Order("id").Find(&receipts).Error
	if err != nil {
		return nil, err
	}

	for i := range receipts {
		repository.FilterLinkedItemsFromReceiptItems(&receipts[i])
	}

	return receipts, nil
}

func (repository ReceiptRepository) GetReceiptsByGroupIds(groupIds []string, querySelect string, queryPreload string) ([]models.Receipt, error) {
	db := repository.GetDB()
	var receipts []models.Receipt

	query := db.Model(models.Receipt{}).Where("group_id IN ?", groupIds).Select(querySelect)
	if len(queryPreload) > 0 {
		query = query.Preload(queryPreload)
	}

	err := query.Find(&receipts).Error
	if err != nil {
		return nil, err
	}

	return receipts, nil
}

// SearchReceiptsByGroupIds returns receipts within the given groups whose name
// matches nameQuery (a substring match; an empty nameQuery matches all),
// ordered by most recent date first and capped at limit. Scoping to the
// caller's group ids is the caller's responsibility. The paidByResolver applies
// the caller's paid-by visibility in SQL BEFORE the limit, so hidden receipts
// can't push visible matches out of the capped result set.
func (repository ReceiptRepository) SearchReceiptsByGroupIds(groupIds []uint, nameQuery string, limit int, paidByResolver PaidByAllowedResolver) ([]models.Receipt, error) {
	db := repository.GetDB()
	var receipts []models.Receipt

	query := db.Model(models.Receipt{}).Where("group_id IN ?", groupIds)
	if len(nameQuery) > 0 {
		query = query.Where("name LIKE ?", "%"+nameQuery+"%")
	}

	query, err := repository.ApplyPaidByDisjunction(query, groupIds, paidByResolver)
	if err != nil {
		return nil, err
	}

	err = query.Order("date desc").Limit(limit).Find(&receipts).Error
	if err != nil {
		return nil, err
	}

	return receipts, nil
}

func (repository ReceiptRepository) GetReceiptsByIds(ids []string, associations []string) ([]models.Receipt, error) {
	query := repository.GetDB().Model(models.Receipt{}).Where("id IN ?", ids)

	hasLinkedItems := false
	if associations != nil {
		for _, association := range associations {
			query = query.Preload(association)
			if association == "ReceiptItems.LinkedItems" {
				hasLinkedItems = true
			}
		}
	}

	var receipts []models.Receipt
	err := query.Find(&receipts).Error
	if err != nil {
		return nil, err
	}

	// Filter linked items if they were loaded
	if hasLinkedItems {
		for i := range receipts {
			repository.FilterLinkedItemsFromReceiptItems(&receipts[i])
		}
	}

	return receipts, nil
}
