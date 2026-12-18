package internal

import (
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
)

// What the commands print after they ended a user's back-office sessions,
// with the access tokens stamped in the server's blacklist or without.
const (
	SessionsEndedStamped    = "The user was signed out of the back office everywhere: their sessions were revoked, and the access tokens they hold are refused from now on."
	SessionsEndedNotStamped = "The user's back-office sessions were revoked.\n" + tokenblacklist.OperatorNotStampedNote
)
