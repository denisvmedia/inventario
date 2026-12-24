package memory_test

import (
	"context"
	"fmt"
	"testing"

	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestGroupActorContract_Memory(t *testing.T) {
	registrytest.RunGroupActorContract(t, func(*testing.T) registrytest.GroupActorEnv {
		ctx := context.Background()
		memberships := memory.NewFactorySet().GroupMembershipRegistry
		users := 0
		join := func(groupID string) func(models.GroupRole) *models.GroupMembership {
			return func(role models.GroupRole) *models.GroupMembership {
				users++
				return must.Must(memberships.Create(ctx, models.GroupMembership{
					TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "tenant-1"},
					GroupID:             groupID,
					MemberUserID:        fmt.Sprintf("user-%d", users),
					Role:                role,
				}))
			}
		}
		return registrytest.GroupActorEnv{
			Ctx: ctx, Memberships: memberships, Join: join("group-a"), JoinAnother: join("group-b"),
		}
	})
}
