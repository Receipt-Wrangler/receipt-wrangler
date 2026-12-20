package repositories

import (
	"errors"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/testdb"
	"receipt-wrangler/api/internal/utils"
	"slices"
	"sort"
	"testing"

	"gorm.io/gorm"
)

func TestNewRoleRepository(t *testing.T) {
	repository := NewRoleRepository(nil)

	if repository.DB == nil {
		utils.PrintTestError(t, repository.DB, "a database instance")
	}

	if repository.TX != nil {
		utils.PrintTestError(t, repository.TX, "nil")
	}
}

func TestCreateAppRolePersistsPermissions(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	perms := []string{permissions.AppUsersCreate, permissions.AppUsersRead}
	role, err := repository.CreateAppRole("App Role", "Description", perms, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if role.ID == 0 {
		utils.PrintTestError(t, role.ID, "non-zero id")
	}

	if len(role.Permissions) != 2 {
		utils.PrintTestError(t, len(role.Permissions), 2)
	}
}

func TestCreateGroupRolePersistsPermissions(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	perms := []string{permissions.GroupReceiptsCreate}
	role, err := repository.CreateGroupRole("Group Role", "Description", perms, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if role.ID == 0 {
		utils.PrintTestError(t, role.ID, "non-zero id")
	}

	if len(role.Permissions) != 1 {
		utils.PrintTestError(t, len(role.Permissions), 1)
	}
}

func TestUpdateAppRolePersistsChanges(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	created, err := repository.CreateAppRole("App Role", "Description", []string{permissions.AppUsersCreate}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	updated, err := repository.UpdateAppRole(created.ID, "Renamed Role", "New description", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if updated.Name != "Renamed Role" {
		utils.PrintTestError(t, updated.Name, "Renamed Role")
	}

	if updated.Description != "New description" {
		utils.PrintTestError(t, updated.Description, "New description")
	}
}

func TestAppRoleSkipDefaultGroupCreationRoundTrips(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	created, err := repository.CreateAppRole("Shared Groups Only", "", []string{permissions.AppUsersRead}, true)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if !created.SkipDefaultGroupCreation {
		utils.PrintTestError(t, created.SkipDefaultGroupCreation, true)
	}

	skips, err := repository.AppRoleSkipsDefaultGroup(created.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if !skips {
		utils.PrintTestError(t, skips, true)
	}

	// Toggling the flag back off must persist — the update uses the map form
	// precisely because GORM's struct Updates skips zero-value bools.
	updated, err := repository.UpdateAppRole(created.ID, "Shared Groups Only", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if updated.SkipDefaultGroupCreation {
		utils.PrintTestError(t, updated.SkipDefaultGroupCreation, false)
	}

	skips, err = repository.AppRoleSkipsDefaultGroup(created.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if skips {
		utils.PrintTestError(t, skips, false)
	}
}

func TestGetAllRolesReturnsSkipDefaultGroupCreation(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	appRole, err := repository.CreateAppRole("Shared Groups Only", "", []string{permissions.AppUsersRead}, true)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	groupRole, err := repository.CreateGroupRole("Group Role", "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	roles, err := repository.GetAllRoles()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	var sawApp, sawGroup bool
	for _, role := range roles {
		if role.Scope == permissions.ScopeApp && role.Id == appRole.ID {
			sawApp = true
			if !role.SkipDefaultGroupCreation {
				utils.PrintTestError(t, role.SkipDefaultGroupCreation, true)
			}
		}
		// A group role never carries the app-only flag.
		if role.Scope == permissions.ScopeGroup && role.Id == groupRole.ID {
			sawGroup = true
			if role.SkipDefaultGroupCreation {
				utils.PrintTestError(t, role.SkipDefaultGroupCreation, false)
			}
		}
	}

	if !sawApp || !sawGroup {
		utils.PrintTestError(t, []bool{sawApp, sawGroup}, []bool{true, true})
	}
}

func TestUpdateGroupRolePersistsChanges(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	created, err := repository.CreateGroupRole("Group Role", "Description", []string{permissions.GroupReceiptsCreate}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	updated, err := repository.UpdateGroupRole(created.ID, "Renamed Group Role", "New description", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if updated.Name != "Renamed Group Role" {
		utils.PrintTestError(t, updated.Name, "Renamed Group Role")
	}

	if updated.Description != "New description" {
		utils.PrintTestError(t, updated.Description, "New description")
	}
}

func TestUpdateAppRoleReplacesPermissions(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	created, err := repository.CreateAppRole("App Role", "Description", []string{permissions.AppUsersCreate, permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	updated, err := repository.UpdateAppRole(created.ID, "App Role", "Description", []string{permissions.AppUsersDelete}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if len(updated.Permissions) != 1 {
		utils.PrintTestError(t, len(updated.Permissions), 1)
		return
	}

	if updated.Permissions[0].Permission != permissions.AppUsersDelete {
		utils.PrintTestError(t, updated.Permissions[0].Permission, permissions.AppUsersDelete)
	}
}

func TestGetAppRoleByIdNotFoundReturnsError(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	_, err := repository.GetAppRoleById(999)
	if !errors.Is(err, gorm.ErrRecordNotFound) {
		utils.PrintTestError(t, err, gorm.ErrRecordNotFound)
	}
}

func TestGetAllRolesReturnsBothScopes(t *testing.T) {
	defer TruncateTestDb()
	CreateTestRoles()

	repository := NewRoleRepository(nil)
	roles, err := repository.GetAllRoles()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if len(roles) != 2 {
		utils.PrintTestError(t, len(roles), 2)
		return
	}

	// App roles come first.
	appRole := roles[0]
	if appRole.Scope != permissions.ScopeApp {
		utils.PrintTestError(t, appRole.Scope, permissions.ScopeApp)
	}
	if len(appRole.Permissions) != 1 || appRole.Permissions[0] != permissions.AppUsersCreate {
		utils.PrintTestError(t, appRole.Permissions, []string{permissions.AppUsersCreate})
	}

	groupRole := roles[1]
	if groupRole.Scope != permissions.ScopeGroup {
		utils.PrintTestError(t, groupRole.Scope, permissions.ScopeGroup)
	}
	if len(groupRole.Permissions) != 1 || groupRole.Permissions[0] != permissions.GroupReceiptsCreate {
		utils.PrintTestError(t, groupRole.Permissions, []string{permissions.GroupReceiptsCreate})
	}
}

func TestGetAppRolePermissions(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	perms := []string{permissions.AppUsersCreate, permissions.AppUsersRead}
	role, err := repository.CreateAppRole("App Role", "", perms, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	got, err := repository.GetAppRolePermissions(role.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	expected := []string{permissions.AppUsersCreate, permissions.AppUsersRead}
	sort.Strings(got)
	sort.Strings(expected)
	if !slices.Equal(got, expected) {
		utils.PrintTestError(t, got, expected)
	}

	// A role with no permissions resolves to an empty (non-nil) slice.
	empty, err := repository.CreateAppRole("Empty Role", "", []string{}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	gotEmpty, err := repository.GetAppRolePermissions(empty.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if gotEmpty == nil || len(gotEmpty) != 0 {
		utils.PrintTestError(t, gotEmpty, "empty slice")
	}
}

func TestGetGroupRolePermissions(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	perms := []string{permissions.GroupReceiptsRead}
	role, err := repository.CreateGroupRole("Group Role", "", perms, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	got, err := repository.GetGroupRolePermissions(role.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if len(got) != 1 || got[0] != permissions.GroupReceiptsRead {
		utils.PrintTestError(t, got, perms)
	}
}

func TestGetUserAppRoleId(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)
	db := GetDB()

	role, err := repository.CreateAppRole("App Role", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	withRole := models.User{Username: "with-role", Password: "password", AppRoleID: &role.ID}
	if err := db.Create(&withRole).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	gotId, err := repository.GetUserAppRoleId(withRole.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if gotId == nil || *gotId != role.ID {
		utils.PrintTestError(t, gotId, role.ID)
	}

	noRole := models.User{Username: "no-role", Password: "password"}
	if err := db.Create(&noRole).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	gotNil, err := repository.GetUserAppRoleId(noRole.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if gotNil != nil {
		utils.PrintTestError(t, gotNil, nil)
	}

	if _, err := repository.GetUserAppRoleId(999); !errors.Is(err, gorm.ErrRecordNotFound) {
		utils.PrintTestError(t, err, gorm.ErrRecordNotFound)
	}
}

func TestGetGroupMemberRoleId(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)
	db := GetDB()

	group := models.Group{Name: "role-id-group"}
	if err := db.Create(&group).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	role, err := repository.CreateGroupRole("Group Role", "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	user := models.User{Username: "member", Password: "password"}
	if err := db.Create(&user).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	member := models.GroupMember{GroupID: group.ID, UserID: user.ID, GroupRoleID: &role.ID}
	if err := db.Create(&member).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	gotId, err := repository.GetGroupMemberRoleId(user.ID, group.ID)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if gotId == nil || *gotId != role.ID {
		utils.PrintTestError(t, gotId, role.ID)
	}

	// A user who is not a member of the group is a record-not-found.
	if _, err := repository.GetGroupMemberRoleId(user.ID, 999); !errors.Is(err, gorm.ErrRecordNotFound) {
		utils.PrintTestError(t, err, gorm.ErrRecordNotFound)
	}
}

func TestSetDefaultAppRoleClearsOthers(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	first, err := repository.CreateAppRole("First", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	second, err := repository.CreateAppRole("Second", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if err := repository.SetDefaultAppRole(first.ID); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if err := repository.SetDefaultAppRole(second.ID); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	defaultId, err := repository.GetDefaultAppRoleId()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if defaultId == nil || *defaultId != second.ID {
		utils.PrintTestError(t, defaultId, second.ID)
	}

	// Exactly one app role is the default.
	var count int64
	if err := GetDB().Model(&models.AppRole{}).Where("is_default = ?", true).Count(&count).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if count != 1 {
		utils.PrintTestError(t, count, 1)
	}
}

func TestSetDefaultGroupRoleClearsOthers(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	first, err := repository.CreateGroupRole("First", "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	second, err := repository.CreateGroupRole("Second", "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	if err := repository.SetDefaultGroupRole(first.ID); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if err := repository.SetDefaultGroupRole(second.ID); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	defaultId, err := repository.GetDefaultGroupRoleId()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if defaultId == nil || *defaultId != second.ID {
		utils.PrintTestError(t, defaultId, second.ID)
	}

	var count int64
	if err := GetDB().Model(&models.GroupRoleDefinition{}).Where("is_default = ?", true).Count(&count).Error; err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if count != 1 {
		utils.PrintTestError(t, count, 1)
	}
}

func TestGetDefaultAppRoleIdNilWhenUnset(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	if _, err := repository.CreateAppRole("Role", "", []string{permissions.AppUsersRead}, false); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	id, err := repository.GetDefaultAppRoleId()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if id != nil {
		utils.PrintTestError(t, id, nil)
	}
}

func TestGetAppRoleIdByName(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	created, err := repository.CreateAppRole("Named Role", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	id, err := repository.GetAppRoleIdByName("Named Role")
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if id == nil || *id != created.ID {
		utils.PrintTestError(t, id, created.ID)
	}

	// An unknown name resolves to nil, not an error.
	missing, err := repository.GetAppRoleIdByName("Nope")
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if missing != nil {
		utils.PrintTestError(t, missing, nil)
	}
}

func TestGetAllRolesReturnsIsDefault(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	role, err := repository.CreateAppRole("Default App", "", []string{permissions.AppUsersRead}, false)
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}
	if err := repository.SetDefaultAppRole(role.ID); err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	roles, err := repository.GetAllRoles()
	if err != nil {
		utils.PrintTestError(t, err, nil)
		return
	}

	found, ok := findRole(roles, "Default App")
	if !ok || !found.IsDefault {
		utils.PrintTestError(t, "Default App IsDefault", true)
	}
}

// The receipt-requirement flags persist, read back through GetAllRoles, and
// toggle back off — the setter uses the map form because GORM's struct Updates
// skips zero-value bools.
func TestGroupRoleReceiptRequirementsRoundTrip(t *testing.T) {
	defer TruncateTestDb()
	repository := NewRoleRepository(nil)

	role, err := repository.CreateGroupRole("Thorough", "", []string{permissions.GroupReceiptsCreate}, nil, nil, nil, false, false)
	if err != nil {
		t.Fatalf("CreateGroupRole: %v", err)
	}

	readBack := func() (bool, bool) {
		t.Helper()
		roles, err := repository.GetAllRoles()
		if err != nil {
			t.Fatalf("GetAllRoles: %v", err)
		}
		for _, view := range roles {
			if view.Scope == permissions.ScopeGroup && view.Id == role.ID {
				return view.RequireReceiptComment, view.RequireReceiptImage
			}
		}
		t.Fatalf("role %d missing from GetAllRoles", role.ID)
		return false, false
	}

	if comment, image := readBack(); comment || image {
		t.Errorf("new role flags = (%v, %v), want (false, false)", comment, image)
	}

	if err := repository.SetGroupRoleReceiptRequirements(role.ID, true, true); err != nil {
		t.Fatalf("SetGroupRoleReceiptRequirements: %v", err)
	}
	if comment, image := readBack(); !comment || !image {
		t.Errorf("flags = (%v, %v), want (true, true)", comment, image)
	}

	if err := repository.SetGroupRoleReceiptRequirements(role.ID, false, true); err != nil {
		t.Fatalf("SetGroupRoleReceiptRequirements: %v", err)
	}
	if comment, image := readBack(); comment || !image {
		t.Errorf("flags = (%v, %v), want (false, true)", comment, image)
	}
}

func TestGetGroupRoleIdsForUser(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer TruncateTestDb()
		db := GetDB()
		repository := NewRoleRepository(nil)

		newUser := func(name string) uint {
			user := models.User{Username: name, Password: "password"}
			if err := db.Create(&user).Error; err != nil {
				t.Fatalf("seed user: %v", err)
			}
			return user.ID
		}
		newRole := func(name string) *uint {
			role, err := repository.CreateGroupRole(name, "", []string{permissions.GroupReceiptsRead}, nil, nil, nil, false, false)
			if err != nil {
				t.Fatalf("seed role: %v", err)
			}
			return &role.ID
		}
		// isAllGroup is written as given because the column is nullable: a group
		// from before it existed holds NULL, and is a real group.
		join := func(userId uint, roleId *uint, isAllGroup any) {
			group := models.Group{Name: "group"}
			if err := db.Create(&group).Error; err != nil {
				t.Fatalf("seed group: %v", err)
			}
			if err := db.Model(&models.Group{}).Where("id = ?", group.ID).Update("is_all_group", isAllGroup).Error; err != nil {
				t.Fatalf("set is_all_group: %v", err)
			}
			if err := db.Create(&models.GroupMember{GroupID: group.ID, UserID: userId, GroupRoleID: roleId}).Error; err != nil {
				t.Fatalf("seed member: %v", err)
			}
		}

		memberId, otherId, loneId := newUser("member"), newUser("other"), newUser("lone")
		shared, beforeColumn, allOnly, others := newRole("Shared"), newRole("Before Column"), newRole("All Only"), newRole("Others")
		join(memberId, shared, false)
		join(memberId, shared, false)
		join(memberId, beforeColumn, nil)
		join(memberId, nil, false)
		join(memberId, allOnly, true)
		join(otherId, others, false)
		join(loneId, allOnly, true)

		for userId, want := range map[uint][]uint{
			memberId: {*shared, *beforeColumn},
			otherId:  {*others},
			loneId:   {},
			999:      {},
		} {
			got, err := repository.GetGroupRoleIdsForUser(userId)
			if err != nil {
				t.Fatalf("GetGroupRoleIdsForUser: %v", err)
			}
			slices.Sort(got)
			if !slices.Equal(got, want) {
				t.Errorf("user %d: got roles %v, want %v", userId, got, want)
			}
		}
	})
}

// GetMemberReceiptRequirementFlags reports only memberships whose role sets a
// flag, and never the synthetic All group.
func TestGetMemberReceiptRequirementFlags(t *testing.T) {
	defer TruncateTestDb()
	db := GetDB()
	repository := NewRoleRepository(nil)

	user := models.User{Username: "flags-user", Password: "p"}
	if err := db.Create(&user).Error; err != nil {
		t.Fatalf("seed user: %v", err)
	}

	requiring, err := repository.CreateGroupRole("Requiring", "", []string{}, nil, nil, nil, false, false)
	if err != nil {
		t.Fatalf("seed role: %v", err)
	}
	if err := repository.SetGroupRoleReceiptRequirements(requiring.ID, true, false); err != nil {
		t.Fatalf("set flags: %v", err)
	}
	plain, err := repository.CreateGroupRole("Plain", "", []string{}, nil, nil, nil, false, false)
	if err != nil {
		t.Fatalf("seed role: %v", err)
	}

	requiredGroup := models.Group{Name: "flags-required"}
	plainGroup := models.Group{Name: "flags-plain"}
	noRoleGroup := models.Group{Name: "flags-no-role"}
	allGroup := models.Group{Name: "flags-all", IsAllGroup: true}
	for _, group := range []*models.Group{&requiredGroup, &plainGroup, &noRoleGroup, &allGroup} {
		if err := db.Create(group).Error; err != nil {
			t.Fatalf("seed group: %v", err)
		}
	}
	for _, member := range []models.GroupMember{
		{GroupID: requiredGroup.ID, UserID: user.ID, GroupRoleID: &requiring.ID},
		{GroupID: plainGroup.ID, UserID: user.ID, GroupRoleID: &plain.ID},
		{GroupID: noRoleGroup.ID, UserID: user.ID},
		{GroupID: allGroup.ID, UserID: user.ID, GroupRoleID: &requiring.ID},
	} {
		if err := db.Create(&member).Error; err != nil {
			t.Fatalf("seed member: %v", err)
		}
	}

	flags, err := repository.GetMemberReceiptRequirementFlags(user.ID, []uint{requiredGroup.ID, plainGroup.ID, noRoleGroup.ID, allGroup.ID, 9999})
	if err != nil {
		t.Fatalf("GetMemberReceiptRequirementFlags: %v", err)
	}
	if len(flags) != 1 {
		t.Fatalf("flags = %+v, want only group %d", flags, requiredGroup.ID)
	}
	if got := flags[requiredGroup.ID]; !got.RequireComment || got.RequireImage {
		t.Errorf("flags[%d] = %+v, want comment only", requiredGroup.ID, got)
	}
}
