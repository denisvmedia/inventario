package services

import (
	"context"
	"errors"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/internal/validationctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var (
	// ErrGroupMoveUnavailable is returned when the database backend cannot
	// move items between groups.
	ErrGroupMoveUnavailable = errx.NewSentinel("moving items between groups is not available")

	// ErrGroupMoveTargetNotFound is returned when the target group is not an
	// active group of the user's tenant that the user belongs to.
	ErrGroupMoveTargetNotFound = errx.NewSentinel("target group not found", registry.ErrNotFound)

	// ErrGroupMoveTargetForbidden is returned when the user may not add items
	// to the target group.
	ErrGroupMoveTargetForbidden = errx.NewSentinel("the user may not add items to the target group")

	// ErrGroupMoveTargetMigrating is returned while the target group's
	// currency changes.
	ErrGroupMoveTargetMigrating = errx.NewSentinel("the target group is changing its currency")
)

// CommodityGroupMoveService moves items to another group of the same tenant.
// It checks the target group; the caller has already checked that the user
// may change items of the source group.
type CommodityGroupMoveService struct {
	factorySet *registry.FactorySet
}

// NewCommodityGroupMoveService returns the service. The move writes its
// history event in its own transaction, so it needs no event service.
func NewCommodityGroupMoveService(factorySet *registry.FactorySet) *CommodityGroupMoveService {
	return &CommodityGroupMoveService{factorySet: factorySet}
}

// Available reports whether the backend can move items between groups.
func (s *CommodityGroupMoveService) Available() bool {
	return s.factorySet != nil && s.factorySet.CommodityGroupMover != nil
}

// ResolveTarget returns the target group named by slug, after checking that
// it is another active group of the user's tenant, that the user may add
// items to it, and that its currency is not changing.
func (s *CommodityGroupMoveService) ResolveTarget(ctx context.Context, user *models.User, source *models.LocationGroup, slug string) (*models.LocationGroup, error) {
	if !s.Available() {
		return nil, errxtrace.Classify(ErrGroupMoveUnavailable)
	}
	target, err := s.factorySet.LocationGroupRegistry.GetBySlug(ctx, user.TenantID, slug)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return nil, errxtrace.Classify(ErrGroupMoveTargetNotFound, errx.Attrs("slug", slug))
		}
		return nil, errxtrace.Wrap("failed to look up target group", err)
	}
	if !target.IsActive() || target.TenantID != user.TenantID {
		return nil, errxtrace.Classify(ErrGroupMoveTargetNotFound, errx.Attrs("slug", slug))
	}
	if target.ID == source.ID {
		return nil, errxtrace.Classify(registry.ErrSameGroup, errx.Attrs("slug", slug))
	}
	membership, err := s.factorySet.GroupMembershipRegistry.GetByGroupAndUser(ctx, target.ID, user.ID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return nil, errxtrace.Classify(ErrGroupMoveTargetNotFound, errx.Attrs("slug", slug))
		}
		return nil, errxtrace.Wrap("failed to look up membership", err)
	}
	if !membership.Role.AtLeast(models.GroupRoleUser) {
		return nil, errxtrace.Classify(ErrGroupMoveTargetForbidden, errx.Attrs("slug", slug))
	}
	if s.factorySet.CurrencyMigrationRegistryFactory != nil {
		inFlight, err := s.factorySet.CurrencyMigrationRegistryFactory.CreateServiceRegistry().InFlightForGroup(ctx, target.ID)
		if err != nil {
			return nil, errxtrace.Wrap("failed to look up currency migrations", err)
		}
		if inFlight != nil {
			return nil, errxtrace.Classify(ErrGroupMoveTargetMigrating, errx.Attrs("slug", slug))
		}
	}
	return target, nil
}

// AreaInGroup reports whether areaID is an area of group.
func (s *CommodityGroupMoveService) AreaInGroup(ctx context.Context, group *models.LocationGroup, areaID string) (bool, error) {
	area, err := s.factorySet.AreaRegistryFactory.CreateServiceRegistry().Get(ctx, areaID)
	if errors.Is(err, registry.ErrNotFound) {
		return false, nil
	}
	if err != nil {
		return false, errxtrace.Wrap("failed to look up area", err)
	}
	return area.GetGroupID() == group.ID && area.GetTenantID() == group.TenantID, nil
}

// GroupMoveRequest is one item to move.
type GroupMoveRequest struct {
	User        *models.User
	Source      *models.LocationGroup
	Target      *models.LocationGroup
	CommodityID string
	AreaID      string
	Prices      *registry.CommodityGroupMovePrices
	// ExpectedCurrency is the target currency the client showed; empty
	// takes the one the target had when it was resolved.
	ExpectedCurrency models.Currency
}

// Move moves one item. The item is validated as it will be stored in the
// target group, with the target group's currency, before anything changes.
func (s *CommodityGroupMoveService) Move(ctx context.Context, req GroupMoveRequest) (*registry.CommodityGroupMoveResult, error) {
	if !s.Available() {
		return nil, errxtrace.Classify(ErrGroupMoveUnavailable)
	}
	// The prices and the validation are for the currency the client showed
	// (or, without one, the target had when it was resolved); the move
	// refuses another one under its locks.
	expected := req.ExpectedCurrency
	if expected == "" {
		expected = req.Target.GroupCurrency
	}
	targetCurrency := string(expected)
	return s.factorySet.CommodityGroupMover.MoveCommodityToGroup(ctx, registry.CommodityGroupMove{
		TenantID:               req.User.TenantID,
		SourceGroupID:          req.Source.ID,
		TargetGroupID:          req.Target.ID,
		UserID:                 req.User.ID,
		CommodityID:            req.CommodityID,
		TargetAreaID:           req.AreaID,
		Prices:                 req.Prices,
		ExpectedTargetCurrency: expected,
		Validate: func(ctx context.Context, c *models.Commodity) error {
			return c.ValidateWithContext(validationctx.WithGroupCurrency(ctx, targetCurrency))
		},
	})
}

// MoveMany moves several items to one area of the target group, item by item.
// An item that fails does not stop the others.
func (s *CommodityGroupMoveService) MoveMany(ctx context.Context, user *models.User, source, target *models.LocationGroup, targets []BulkTarget, areaID string, expectedCurrency models.Currency) BulkOutcome {
	var outcome BulkOutcome
	for _, t := range targets {
		_, err := s.Move(ctx, GroupMoveRequest{
			User: user, Source: source, Target: target, CommodityID: t.ID, AreaID: areaID,
			ExpectedCurrency: expectedCurrency,
		})
		if err != nil {
			outcome.fail(t.ID, t.name(), err)
			continue
		}
		outcome.Succeeded = append(outcome.Succeeded, t.ID)
	}
	return outcome
}
