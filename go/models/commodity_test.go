package models_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/internal/validationctx"
	"go.5x5.cz/inventario/models"
)

func TestCommodityStatus_IsValid_HappyPaths(t *testing.T) {
	c := qt.New(t)

	testCases := []struct {
		name   string
		status models.CommodityStatus
	}{
		{"InUse", models.CommodityStatusInUse},
		{"Sold", models.CommodityStatusSold},
		{"Lost", models.CommodityStatusLost},
		{"Disposed", models.CommodityStatusDisposed},
		{"WrittenOff", models.CommodityStatusWrittenOff},
		{"Donated", models.CommodityStatusDonated},
		{"Stolen", models.CommodityStatusStolen},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			c.Assert(tc.status.IsValid(), qt.IsTrue)
		})
	}
}

func TestCommodityStatus_IsValid_Invalid(t *testing.T) {
	c := qt.New(t)
	c.Assert(models.CommodityStatus("invalid_status").IsValid(), qt.IsFalse)
}

func TestCommodityStatus_IsValid_Empty(t *testing.T) {
	c := qt.New(t)
	c.Assert(models.CommodityStatus("").IsValid(), qt.IsFalse)
}

func TestCommodityStatus_Validate_Valid(t *testing.T) {
	c := qt.New(t)
	status := models.CommodityStatusInUse

	err := status.Validate()
	c.Assert(err, qt.IsNil)
}

func TestCommodityStatus_Validate_Invalid(t *testing.T) {
	c := qt.New(t)
	status := models.CommodityStatus("invalid_status")

	err := status.Validate()
	c.Assert(err, qt.IsNotNil)
	c.Assert(err.Error(), qt.Equals, "invalid status")
}

func TestCommodityType_IsValid_HappyPaths(t *testing.T) {
	c := qt.New(t)

	testCases := []struct {
		name  string
		cType models.CommodityType
	}{
		{"WhiteGoods", models.CommodityTypeWhiteGoods},
		{"Electronics", models.CommodityTypeElectronics},
		{"Equipment", models.CommodityTypeEquipment},
		{"Furniture", models.CommodityTypeFurniture},
		{"Clothes", models.CommodityTypeClothes},
		{"Other", models.CommodityTypeOther},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			c.Assert(tc.cType.IsValid(), qt.IsTrue)
		})
	}
}

func TestCommodityType_IsValid_CustomSlugs(t *testing.T) {
	c := qt.New(t)

	for _, slug := range []string{"vehicle", "power-tools", "white_goods", "автомобиль", "type-2", strings.Repeat("a", 64)} {
		c.Run(slug, func(c *qt.C) {
			c.Assert(models.CommodityType(slug).IsValid(), qt.IsTrue)
		})
	}
}

func TestCommodityType_IsValid_Invalid(t *testing.T) {
	c := qt.New(t)

	for _, slug := range []string{"Vehicle", "power tools", "-vehicle", "vehicle-", "a--b", "a_-b", "car!", strings.Repeat("a", 65)} {
		c.Run(slug, func(c *qt.C) {
			c.Assert(models.CommodityType(slug).IsValid(), qt.IsFalse)
		})
	}
}

func TestCommodityType_IsBuiltin(t *testing.T) {
	c := qt.New(t)

	for _, b := range models.BuiltinItemTypes {
		c.Assert(b.Slug.IsBuiltin(), qt.IsTrue)
	}
	c.Assert(models.CommodityType("vehicle").IsBuiltin(), qt.IsFalse)
	c.Assert(models.CommodityType("white-goods").IsBuiltin(), qt.IsFalse)
}

func TestCommodityType_IsValid_Empty(t *testing.T) {
	c := qt.New(t)
	c.Assert(models.CommodityType("").IsValid(), qt.IsFalse)
}

func TestCommodityType_Validate_Valid(t *testing.T) {
	c := qt.New(t)
	cType := models.CommodityTypeWhiteGoods

	err := cType.Validate()
	c.Assert(err, qt.IsNil)
}

func TestCommodityType_Validate_Invalid(t *testing.T) {
	c := qt.New(t)
	cType := models.CommodityType("Invalid Type")

	err := cType.Validate()
	c.Assert(err, qt.IsNotNil)
	c.Assert(err.Error(), qt.Equals, "invalid type")
}

func TestCommodity_Validate(t *testing.T) {
	c := qt.New(t)

	commodity := &models.Commodity{}
	err := commodity.Validate()
	c.Assert(err, qt.IsNotNil)
	c.Assert(err.Error(), qt.Equals, "must use validate with context")
}

func TestCommodity_ValidateWithContext_HappyPaths(t *testing.T) {
	c := qt.New(t)

	testCases := []struct {
		name      string
		commodity models.Commodity
		ctxFunc   func(context.Context) context.Context
	}{
		{
			name: "Valid commodity with group currency",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil, // Must be zero when currency is group currency
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			ctxFunc: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
		},
		{
			name: "Valid commodity with different currency",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "EUR",
				ConvertedOriginalPrice: new(decimal.NewFromFloat(110.00)),
				CurrentPrice:           new(decimal.NewFromFloat(105.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			ctxFunc: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
		},
		{
			name: "Valid draft commodity",
			commodity: models.Commodity{
				Name:                  "Draft Commodity",
				ShortName:             "DC",
				Type:                  models.CommodityTypeElectronics,
				AreaID:                new("area1"),
				Count:                 1,
				Status:                models.CommodityStatusInUse,
				OriginalPriceCurrency: "USD", // Need to set a valid currency
				Draft:                 true,
			},
			ctxFunc: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
		},
		{
			// Issue #1986: area is optional — a nil AreaID (no area) validates.
			name: "Valid unassigned commodity (nil area)",
			commodity: models.Commodity{
				Name:                   "Unassigned Commodity",
				ShortName:              "UC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 nil,
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			ctxFunc: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
		},
		{
			// Issue #1986: an empty-string AreaID is also "no area" and validates
			// (the model no longer enforces NotEmpty on the field).
			name: "Valid unassigned commodity (empty area)",
			commodity: models.Commodity{
				Name:                   "Unassigned Commodity",
				ShortName:              "UC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new(""),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			ctxFunc: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
		},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			ctx := tc.ctxFunc(context.Background())
			err := tc.commodity.ValidateWithContext(ctx)
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestCommodity_ValidateWithContext_UnhappyPaths(t *testing.T) {
	c := qt.New(t)

	// Create a valid commodity as a base for our tests
	validCommodity := models.Commodity{
		Name:                   "Test Commodity",
		ShortName:              "TC",
		Type:                   models.CommodityTypeElectronics,
		AreaID:                 new("area1"),
		Count:                  1,
		OriginalPrice:          new(decimal.NewFromFloat(100.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil,
		CurrentPrice:           new(decimal.NewFromFloat(90.00)),
		Status:                 models.CommodityStatusInUse,
	}

	testCases := []struct {
		name            string
		modifyCommodity func(*models.Commodity)
		modifyContext   func(context.Context) context.Context
		errorContains   string
	}{
		{
			name:            "Missing group currency",
			modifyCommodity: func(*models.Commodity) {},
			modifyContext: func(context.Context) context.Context {
				return context.Background() // No currency in context
			},
			errorContains: "group currency not set",
		},
		{
			name: "Missing name",
			modifyCommodity: func(c *models.Commodity) {
				c.Name = ""
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "name: cannot be blank",
		},
		{
			name: "Missing short name",
			modifyCommodity: func(c *models.Commodity) {
				c.ShortName = ""
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "short_name: cannot be blank",
		},
		{
			name: "Invalid count",
			modifyCommodity: func(c *models.Commodity) {
				c.Count = 0
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "count: cannot be blank",
		},
		{
			name: "Missing status",
			modifyCommodity: func(c *models.Commodity) {
				c.Status = ""
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "status: cannot be blank",
		},
		{
			name: "Malformed purchase date",
			modifyCommodity: func(c *models.Commodity) {
				c.PurchaseDate = models.ToPDate("2023-13-45")
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "purchase_date",
		},
		{
			// #1611: sale_price + non-sold status is a per-row invariant.
			name: "sale_price forbidden when status is lost",
			modifyCommodity: func(c *models.Commodity) {
				c.Status = models.CommodityStatusLost
				c.PurchaseDate = models.ToPDate("2026-01-01")
				price := decimal.NewFromFloat(10)
				c.SalePrice = &price
				c.StatusDate = models.ToPDate("2026-05-17")
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "sale_price",
		},
		{
			// A sale price belongs to a sale, not to an item given away.
			name: "sale_price forbidden when status is donated",
			modifyCommodity: func(c *models.Commodity) {
				c.Status = models.CommodityStatusDonated
				c.PurchaseDate = models.ToPDate("2026-01-01")
				c.SalePrice = new(decimal.NewFromFloat(10))
				c.StatusDate = models.ToPDate("2026-05-17")
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "sale_price",
		},
		{
			name: "sale_price forbidden when status is stolen",
			modifyCommodity: func(c *models.Commodity) {
				c.Status = models.CommodityStatusStolen
				c.PurchaseDate = models.ToPDate("2026-01-01")
				c.SalePrice = new(decimal.NewFromFloat(10))
				c.StatusDate = models.ToPDate("2026-05-17")
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "sale_price",
		},
		{
			// #1611: status_date + in_use is a per-row invariant. Forces
			// the FE to clear the metadata on revert.
			name: "status_date forbidden when status is in_use",
			modifyCommodity: func(c *models.Commodity) {
				c.PurchaseDate = models.ToPDate("2026-01-01")
				c.StatusDate = models.ToPDate("2026-05-17")
			},
			modifyContext: func(ctx context.Context) context.Context {
				return validationctx.WithGroupCurrency(ctx, "USD")
			},
			errorContains: "status_date",
		},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			// Create a copy of the valid commodity for this test case
			commodity := validCommodity

			// Apply the modifications for this test case
			tc.modifyCommodity(&commodity)
			ctx := tc.modifyContext(context.Background())

			// Run the validation
			err := commodity.ValidateWithContext(ctx)

			// Check the results
			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tc.errorContains)
		})
	}
}

func TestCommodity_ValidateWithContext_PriceValidation_HappyPath(t *testing.T) {
	c := qt.New(t)

	testCases := []struct {
		name          string
		commodity     models.Commodity
		groupCurrency string
	}{
		{
			name: "Group currency with zero converted price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
		},
		{
			name: "Non-group currency with converted price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "EUR",
				ConvertedOriginalPrice: new(decimal.NewFromFloat(110.00)),
				CurrentPrice:           new(decimal.NewFromFloat(105.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
		},
		{
			name: "Non-group currency with only current price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "EUR",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(105.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
		},
		{
			// #1625: same-currency commodity may omit current_price; PriceRule
			// allows the all-zero case when original price carries the
			// canonical value and no conversion is needed. Uses the struct
			// zero value (decimal.Decimal{}, value=nil) — the form the field
			// takes when the FE omits it or sends JSON null — because that is
			// the path validation.Required actually rejects.
			name: "Group currency with omitted current price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.Decimal{}),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
		},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			ctx := validationctx.WithGroupCurrency(context.Background(), tc.groupCurrency)
			err := tc.commodity.ValidateWithContext(ctx)
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestCommodity_ValidateWithContext_PriceValidation_UnhappyPaths(t *testing.T) {
	c := qt.New(t)

	testCases := []struct {
		name          string
		commodity     models.Commodity
		groupCurrency string
		errorContains string
	}{
		{
			name: "Group currency with non-zero converted price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: new(decimal.NewFromFloat(100.00)),
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
			errorContains: "converted original price must be zero",
		},
		{
			name: "Non-group currency with zero converted price and zero current price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "EUR",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           nil,
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			groupCurrency: "USD",
			errorContains: "converted original price or current price must be set",
		},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			ctx := validationctx.WithGroupCurrency(context.Background(), tc.groupCurrency)
			err := tc.commodity.ValidateWithContext(ctx)

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tc.errorContains)
		})
	}
}

func TestCommodity_ValidateWithContext_NegativePrices(t *testing.T) {
	testCases := []struct {
		name          string
		commodity     models.Commodity
		shouldBeValid bool
		errorContains string
	}{
		{
			name: "Negative original price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(-100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			shouldBeValid: false,
			errorContains: "must be no less than 0",
		},
		{
			name: "Negative original converted price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: new(decimal.NewFromFloat(-100.00)),
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			shouldBeValid: false,
			errorContains: "must be no less than 0",
		},
		{
			name: "Negative current price",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(-90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			shouldBeValid: false,
			errorContains: "must be no less than 0",
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)

			ctx := validationctx.WithGroupCurrency(context.Background(), "USD")
			err := tc.commodity.ValidateWithContext(ctx)

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tc.errorContains)
		})
	}
}

func TestCommodity_ValidateWithContext_NameLength(t *testing.T) {
	c := qt.New(t)

	// Create a very long name
	longName := strings.Repeat("a", 256)
	longShortName := strings.Repeat("a", 41)

	testCases := []struct {
		name          string
		commodity     models.Commodity
		errorContains string
	}{
		{
			name: "Too long name",
			commodity: models.Commodity{
				Name:                   longName,
				ShortName:              "TC",
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			errorContains: "the length must be between",
		},
		{
			name: "Too long short name",
			commodity: models.Commodity{
				Name:                   "Test Commodity",
				ShortName:              longShortName,
				Type:                   models.CommodityTypeElectronics,
				AreaID:                 new("area1"),
				Count:                  1,
				OriginalPrice:          new(decimal.NewFromFloat(100.00)),
				OriginalPriceCurrency:  "USD",
				ConvertedOriginalPrice: nil,
				CurrentPrice:           new(decimal.NewFromFloat(90.00)),
				Status:                 models.CommodityStatusInUse,
				PurchaseDate:           models.ToPDate("2023-01-01"),
			},
			errorContains: "the length must be between 1 and 40",
		},
	}

	for _, tc := range testCases {
		c.Run(tc.name, func(c *qt.C) {
			ctx := validationctx.WithGroupCurrency(context.Background(), "USD")
			err := tc.commodity.ValidateWithContext(ctx)

			c.Assert(err, qt.IsNotNil)
			c.Assert(err.Error(), qt.Contains, tc.errorContains)
		})
	}
}

func TestCommodity_ValidateWithContext_BrandAndModel(t *testing.T) {
	valid := func(mutate func(*models.Commodity)) models.Commodity {
		cm := models.Commodity{
			Name:                  "Dishwasher",
			ShortName:             "Dishwasher",
			Type:                  models.CommodityTypeWhiteGoods,
			AreaID:                new("area1"),
			Count:                 1,
			OriginalPriceCurrency: "USD",
			Status:                models.CommodityStatusInUse,
		}
		mutate(&cm)
		return cm
	}
	for _, tc := range []struct {
		name    string
		mutate  func(*models.Commodity)
		wantErr string
	}{
		{name: "both empty", mutate: func(*models.Commodity) {}},
		{name: "at the limit, counted in runes", mutate: func(cm *models.Commodity) {
			cm.Brand = strings.Repeat("é", models.MaxCommodityBrandRunes)
			cm.Model = strings.Repeat("ß", models.MaxCommodityModelRunes)
		}},
		{name: "brand too long", mutate: func(cm *models.Commodity) {
			cm.Brand = strings.Repeat("a", models.MaxCommodityBrandRunes+1)
		}, wantErr: "brand: the length must be no more than 100"},
		{name: "model too long", mutate: func(cm *models.Commodity) {
			cm.Model = strings.Repeat("a", models.MaxCommodityModelRunes+1)
		}, wantErr: "model: the length must be no more than 100"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			cm := valid(tc.mutate)
			err := cm.ValidateWithContext(validationctx.WithGroupCurrency(context.Background(), "USD"))
			if tc.wantErr == "" {
				c.Assert(err, qt.IsNil)
				return
			}
			c.Assert(err, qt.ErrorMatches, ".*"+tc.wantErr+".*")
		})
	}
}

func TestCommodity_JSONMarshaling(t *testing.T) {
	c := qt.New(t)

	// Create a commodity with all fields populated
	commodity := models.Commodity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			EntityID: models.EntityID{
				ID: "test-id",
			},
			TenantID: "test-tenant",
		},
		Name:                   "Test Commodity",
		ShortName:              "TC",
		Type:                   models.CommodityTypeElectronics,
		AreaID:                 new("area1"),
		Count:                  2,
		OriginalPrice:          new(decimal.NewFromFloat(100.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil, // Must be zero when currency is group currency
		CurrentPrice:           new(decimal.NewFromFloat(90.00)),
		SerialNumber:           "SN123456",
		ExtraSerialNumbers:     []string{"SN654321", "SN789012"},
		PartNumbers:            []string{"P123", "P456"},
		Tags:                   []string{"tag1", "tag2"},
		Status:                 models.CommodityStatusInUse,
		PurchaseDate:           models.ToPDate("2023-01-01"),
		RegisteredDate:         models.ToPDate("2023-01-02"),
		LastModifiedDate:       models.ToPDate("2023-01-03"),
		URLs:                   []*models.URL{{Scheme: "http", Host: "example.com"}},
		Comments:               "Test comments",
		Draft:                  false,
	}

	// Marshal to JSON
	data, err := json.Marshal(commodity)
	c.Assert(err, qt.IsNil)

	// Unmarshal back to a new commodity
	var newCommodity models.Commodity
	err = json.Unmarshal(data, &newCommodity)
	c.Assert(err, qt.IsNil)

	// Verify fields match
	c.Assert(newCommodity.ID, qt.Equals, commodity.ID)
	c.Assert(newCommodity.Name, qt.Equals, commodity.Name)
	c.Assert(newCommodity.ShortName, qt.Equals, commodity.ShortName)
	c.Assert(newCommodity.Type, qt.Equals, commodity.Type)
	// AreaID is a *string (issue #1986); compare values across the JSON round-trip.
	c.Assert(newCommodity.AreaID, qt.DeepEquals, commodity.AreaID)
	c.Assert(newCommodity.Count, qt.Equals, commodity.Count)
	c.Assert(models.SamePrice(newCommodity.OriginalPrice, commodity.OriginalPrice), qt.IsTrue)
	c.Assert(newCommodity.OriginalPriceCurrency, qt.Equals, commodity.OriginalPriceCurrency)
	c.Assert(models.SamePrice(newCommodity.ConvertedOriginalPrice, commodity.ConvertedOriginalPrice), qt.IsTrue)
	c.Assert(models.SamePrice(newCommodity.CurrentPrice, commodity.CurrentPrice), qt.IsTrue)
	c.Assert(newCommodity.SerialNumber, qt.Equals, commodity.SerialNumber)
	c.Assert(newCommodity.ExtraSerialNumbers, qt.DeepEquals, commodity.ExtraSerialNumbers)
	c.Assert(newCommodity.PartNumbers, qt.DeepEquals, commodity.PartNumbers)
	c.Assert(newCommodity.Tags, qt.DeepEquals, commodity.Tags)
	c.Assert(newCommodity.Status, qt.Equals, commodity.Status)

	// For PDate fields, we need to compare the string values since they're pointers
	// Check that both PurchaseDate pointers are non-nil
	c.Assert(commodity.PurchaseDate, qt.IsNotNil)
	c.Assert(newCommodity.PurchaseDate, qt.IsNotNil)
	// Compare the string values
	c.Assert(string(*newCommodity.PurchaseDate), qt.Equals, string(*commodity.PurchaseDate))

	// Check that both RegisteredDate pointers are non-nil
	c.Assert(commodity.RegisteredDate, qt.IsNotNil)
	c.Assert(newCommodity.RegisteredDate, qt.IsNotNil)
	// Compare the string values
	c.Assert(string(*newCommodity.RegisteredDate), qt.Equals, string(*commodity.RegisteredDate))

	// Check that both LastModifiedDate pointers are non-nil
	c.Assert(commodity.LastModifiedDate, qt.IsNotNil)
	c.Assert(newCommodity.LastModifiedDate, qt.IsNotNil)
	// Compare the string values
	c.Assert(string(*newCommodity.LastModifiedDate), qt.Equals, string(*commodity.LastModifiedDate))

	c.Assert(newCommodity.Comments, qt.Equals, commodity.Comments)
	c.Assert(newCommodity.Draft, qt.Equals, commodity.Draft)
}

// TestCommodity_ValidateWithContext_QuantityForbidsWarranty locks
// issue #1554's model-layer invariant: a commodity with Count > 1
// (a bundle of interchangeable units, not a single tracked instance)
// cannot carry warranty fields. The check fires both for an explicit
// expiry date and for the notes — clearing either alone is not a
// half-fix, the bundle row simply doesn't model a warranty.
func TestCommodity_ValidateWithContext_QuantityForbidsWarranty(t *testing.T) {
	c := qt.New(t)
	ctx := validationctx.WithGroupCurrency(context.Background(), "USD")
	expires := models.ToPDate("2027-01-01")

	base := models.Commodity{
		Name:                   "Pack of bulbs",
		ShortName:              "bulbs",
		Type:                   models.CommodityTypeOther,
		AreaID:                 new("area1"),
		Count:                  12,
		OriginalPrice:          new(decimal.NewFromFloat(20.00)),
		OriginalPriceCurrency:  "USD",
		ConvertedOriginalPrice: nil,
		CurrentPrice:           new(decimal.NewFromFloat(18.00)),
		Status:                 models.CommodityStatusInUse,
		PurchaseDate:           models.ToPDate("2026-01-01"),
	}

	c.Run("count>1 with warranty expiry rejected", func(c *qt.C) {
		commodity := base
		commodity.WarrantyExpiresAt = expires
		err := commodity.ValidateWithContext(ctx)
		c.Assert(err, qt.IsNotNil)
		c.Assert(err.Error(), qt.Contains, "warranty cannot be tracked")
	})

	c.Run("count>1 with warranty notes rejected", func(c *qt.C) {
		commodity := base
		commodity.WarrantyNotes = "covers parts only"
		err := commodity.ValidateWithContext(ctx)
		c.Assert(err, qt.IsNotNil)
		c.Assert(err.Error(), qt.Contains, "warranty notes cannot be set")
	})

	c.Run("count>1 with no warranty fields passes", func(c *qt.C) {
		commodity := base
		err := commodity.ValidateWithContext(ctx)
		c.Assert(err, qt.IsNil)
	})

	c.Run("count=1 with warranty fields passes", func(c *qt.C) {
		commodity := base
		commodity.Count = 1
		commodity.WarrantyExpiresAt = expires
		commodity.WarrantyNotes = "covers parts only"
		err := commodity.ValidateWithContext(ctx)
		c.Assert(err, qt.IsNil)
	})
}

func TestCommodity_NormalizeAreaID(t *testing.T) {
	testCases := []struct {
		name string
		in   *string
		want *string
	}{
		{"empty string collapses to nil", new(""), nil},
		{"nil stays nil", nil, nil},
		{"real id preserved", new("area-1"), new("area-1")},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			commodity := models.Commodity{AreaID: tc.in}
			commodity.NormalizeAreaID()
			if tc.want == nil {
				c.Assert(commodity.AreaID, qt.IsNil)
			} else {
				c.Assert(commodity.AreaID, qt.IsNotNil)
				c.Assert(*commodity.AreaID, qt.Equals, *tc.want)
			}
		})
	}
}

func TestCommodity_NormalizeCoverFileID(t *testing.T) {
	testCases := []struct {
		name string
		in   *string
		want *string
	}{
		{"no cover stays no cover", nil, nil},
		{"an empty ID is no cover", new(""), nil},
		{"a blank ID is no cover", new("  "), nil},
		{"an ID stays", new("file-1"), new("file-1")},
		{"an ID is trimmed", new(" file-1 "), new("file-1")},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			commodity := models.Commodity{CoverFileID: tc.in}
			commodity.NormalizeCoverFileID()
			c.Assert(commodity.CoverFileID, qt.DeepEquals, tc.want)
		})
	}
}
