package memory_test

import (
	"context"
	"fmt"
	"testing"

	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

// newGroupActorEnv returns a group without members in an empty store.
func newGroupActorEnv() (registrytest.GroupActorEnv, *registry.FactorySet) {
	ctx := context.Background()
	fs := memory.NewFactorySet()
	users := 0
	join := func(groupID string) func(models.GroupRole) *models.GroupMembership {
		return func(role models.GroupRole) *models.GroupMembership {
			users++
			return must.Must(fs.GroupMembershipRegistry.Create(ctx, models.GroupMembership{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "tenant-1"},
				GroupID:             groupID,
				MemberUserID:        fmt.Sprintf("user-%d", users),
				Role:                role,
			}))
		}
	}
	return registrytest.GroupActorEnv{
		Ctx: ctx, Memberships: fs.GroupMembershipRegistry, Join: join("group-a"), JoinAnother: join("group-b"),
	}, fs
}

func TestGroupActorContract_Memory(t *testing.T) {
	registrytest.RunGroupActorContract(t, func(*testing.T) registrytest.GroupActorEnv {
		env, _ := newGroupActorEnv()
		return env
	})
}

func TestUserPurgeOwnerContract_Memory(t *testing.T) {
	registrytest.RunUserPurgeOwnerContract(t, func(*testing.T) (registrytest.GroupActorEnv, *registry.FactorySet) {
		return newGroupActorEnv()
	})
}

func TestUserPurgeRefusalOrderContract_Memory(t *testing.T) {
	registrytest.RunUserPurgeRefusalOrderContract(t, func(*testing.T) (registrytest.GroupActorEnv, *registry.FactorySet) {
		return newGroupActorEnv()
	})
}
