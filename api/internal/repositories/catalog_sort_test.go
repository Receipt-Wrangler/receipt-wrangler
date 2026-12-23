package repositories

import (
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/testdb"
	"testing"
)

// The category and tag tables sort by a column named in the request. GORM's
// identifier quoting does not contain an arbitrary name, so only listed columns
// may reach the query.
func TestCategoryAndTagSortOnlyAcceptListedColumns(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer TruncateTestDb()
		if err := GetDB().Create(&models.Category{Name: "c"}).Error; err != nil {
			t.Fatalf("seeding category: %v", err)
		}
		if err := GetDB().Create(&models.Tag{Name: "t"}).Error; err != nil {
			t.Fatalf("seeding tag: %v", err)
		}

		sorts := map[string]func(commands.PagedRequestCommand) (int, error){
			"categories": func(command commands.PagedRequestCommand) (int, error) {
				rows, err := NewCategoryRepository(nil).GetAllPagedCategories(command)
				return len(rows), err
			},
			"tags": func(command commands.PagedRequestCommand) (int, error) {
				rows, err := NewTagsRepository(nil).GetAllPagedTags(command)
				return len(rows), err
			},
		}

		for table, list := range sorts {
			for _, orderBy := range []string{"id", "name", "description", "numberOfReceipts"} {
				rows, err := list(commands.PagedRequestCommand{
					Page: 1, PageSize: 10, OrderBy: orderBy, SortDirection: commands.DESCENDING,
				})
				if err != nil || rows != 1 {
					t.Errorf("%s by %q: rows = %d, err = %v; want 1 row", table, orderBy, rows, err)
				}
			}

			for _, orderBy := range []string{"", "created_at", ".name", "name..name", "``name", `""name`} {
				_, err := list(commands.PagedRequestCommand{Page: 1, PageSize: 10, OrderBy: orderBy})
				if err == nil || err.Error() != "invalid column: "+orderBy {
					t.Errorf("%s by %q: err = %v, want it refused before the query", table, orderBy, err)
				}
			}
		}
	})
}
