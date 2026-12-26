import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import { groupKeys } from "@/features/group/keys"
import { getAccessToken } from "@/lib/auth-storage"

import {
  changePassword,
  completeLoginMFA,
  deleteAccount,
  disableMFA,
  forgotPassword,
  getCurrentUser,
  getMFAStatus,
  login,
  logout,
  regenerateMFABackupCodes,
  register,
  removeAvatar,
  requestMagicLink,
  resendVerification,
  resetPassword,
  startMFASetup,
  updateProfile,
  uploadAvatar,
  verifyEmail,
  verifyMagicLink,
  verifyMFASetup,
  type AvatarUploadResponse,
  type ChangePasswordRequest,
  type CompleteLoginMFARequest,
  type CurrentUser,
  type DisableMFARequest,
  type LoginOutcome,
  type MFASetupBody,
  type MFAStatus,
  type RegisterRequest,
  type RegisterResponse,
  type UpdateProfileRequest,
  type VerifyEmailResponse,
} from "./api"
import { authKeys } from "./keys"

// Reads the authenticated user. The query only runs when an access token is
// present in localStorage — without a token /auth/me would 401, http.ts would
// try to refresh, the refresh would also 401, and we'd race the route guard
// to /login. Skipping the query for the no-token case lets ProtectedRoute
// handle the redirect cleanly via <Navigate> instead.
export function useCurrentUser() {
  return useQuery<CurrentUser>({
    queryKey: authKeys.currentUser(),
    queryFn: ({ signal }) => getCurrentUser(signal),
    enabled: !!getAccessToken(),
  })
}

// useHasPassword reports whether the signed-in user has an in-app password
// hash on file. OAuth-only sign-ups (#1394) land with an empty hash — the FE
// uses this hint to swap the regular Change Password form (requires
// `current_password`) for the Set-Password form (no current password to
// verify). The BE's /auth/change-password handler re-derives the branch
// from the row's PasswordHash, so this is a UI-only hint.
//
// /auth/me carries `has_password` on the wire (the handler stamps it from
// User.HasPasswordSet() — #1394); the tolerant cast just tolerates the field
// being absent while the boot probe is still in flight. Default `true` for
// the no-user / not-yet-loaded case so the regular flow renders for every
// existing user and OAuth-only state is opt-in via the explicit "Set a
// password" CTA (Settings → Connected Accounts). The #1395 unlink guard
// relies on this returning the real value once /auth/me has resolved.
export function useHasPassword(): boolean {
  const { data: user } = useCurrentUser()
  if (!user) return true
  const wire = (user as unknown as { has_password?: boolean }).has_password
  return wire === undefined ? true : wire
}

// Sign-out. The hook does no cache work: logout() removes the stored token
// whether or not the request succeeds, and AuthProvider then clears every
// cached query and mutation (see onAuthIdentityChange in lib/auth-storage).
// There is no optimistic step and no rollback. Clearing while the old token
// is still valid would refetch every mounted query during the request, and
// restoring the previous user after a failed request would put their data
// back into a signed-out cache.
export function useLogout() {
  return useMutation<void, Error, void>({
    mutationFn: () => logout(),
    meta: { changesIdentity: true },
  })
}

interface LoginVars {
  email: string
  password: string
}

// Login mutation: on success, seed the cached user so ProtectedRoute can
// short-circuit the boot probe and render the protected tree without a
// /auth/me round-trip. The cache is already empty by then: login() stores
// the new token before it resolves, and AuthProvider clears every query and
// mutation when the signed-in user changes, so nothing cached for a previous
// user survives into this session.
//
// When the backend short-circuits with `mfa_required`, the mutation
// resolves with that variant (no tokens have been stored yet) — the
// page is expected to switch into the MFA-prompt sub-flow and resolve
// the second step with useCompleteLoginMFA below.
export function useLogin() {
  const queryClient = useQueryClient()
  return useMutation<LoginOutcome, Error, LoginVars>({
    mutationFn: ({ email, password }) => login(email, password),
    meta: { changesIdentity: true },
    onSuccess: (outcome) => {
      if (outcome.kind === "ok") {
        if (outcome.user) {
          queryClient.setQueryData(authKeys.currentUser(), outcome.user)
        }
        queryClient.invalidateQueries({ queryKey: authKeys.all })
      }
    },
  })
}

// useCompleteLoginMFA mirrors useLogin for the second step: it consumes
// the mfa_token issued by step-1 + the TOTP/backup code, persists the
// resulting tokens, and seeds the user cache. Treat the resolved
// promise as "you are now signed in" — the page navigates onward.
export function useCompleteLoginMFA() {
  const queryClient = useQueryClient()
  return useMutation<CurrentUser | undefined, Error, CompleteLoginMFARequest>({
    mutationFn: (req) => completeLoginMFA(req),
    meta: { changesIdentity: true },
    onSuccess: (user) => {
      if (user) {
        queryClient.setQueryData(authKeys.currentUser(), user)
      }
      queryClient.invalidateQueries({ queryKey: authKeys.all })
    },
  })
}

export function useRegister() {
  return useMutation<RegisterResponse, Error, RegisterRequest>({
    mutationFn: (req) => register(req),
  })
}

// useRequestMagicLink fires the "email me a sign-in link" request from the
// login page. Mirrors useForgotPassword: a single email arg, a generic
// (anti-enumeration) success message, no cache effects.
export function useRequestMagicLink() {
  return useMutation<string, Error, string>({
    mutationFn: (email) => requestMagicLink(email),
  })
}

// useMagicLinkVerify mirrors useLogin for the link-verify step: it consumes
// the token from the emailed link and resolves with a LoginOutcome. On a
// non-MFA success the tokens are already stored by verifyMagicLink, so we
// seed the cached user (short-circuiting the boot probe) and invalidate the
// auth namespace. On an `mfa_required` outcome no tokens were issued — the
// page hands off to <MFAChallenge>, which seeds the cache on completion.
export function useMagicLinkVerify() {
  const queryClient = useQueryClient()
  return useMutation<LoginOutcome, Error, string>({
    mutationFn: (token) => verifyMagicLink(token),
    meta: { changesIdentity: true },
    onSuccess: (outcome) => {
      if (outcome.kind === "ok") {
        if (outcome.user) {
          queryClient.setQueryData(authKeys.currentUser(), outcome.user)
        }
        queryClient.invalidateQueries({ queryKey: authKeys.all })
      }
    },
  })
}

export function useVerifyEmail() {
  return useMutation<VerifyEmailResponse, Error, string>({
    mutationFn: (token) => verifyEmail(token),
  })
}

export function useResendVerification() {
  return useMutation<string, Error, string>({
    mutationFn: (email) => resendVerification(email),
  })
}

export function useForgotPassword() {
  return useMutation<string, Error, string>({
    mutationFn: (email) => forgotPassword(email),
  })
}

interface ResetPasswordVars {
  token: string
  newPassword: string
}

export function useResetPassword() {
  return useMutation<string, Error, ResetPasswordVars>({
    mutationFn: ({ token, newPassword }) => resetPassword(token, newPassword),
  })
}

// Updates the authenticated user's profile (name + default_group_id).
// On success we set the new user object directly into the cache so the
// next /auth/me read short-circuits and consumers see the fresh values
// immediately, then invalidate the auth namespace so anything tied to
// the user identity (e.g. RootRedirect's default_group_id) refetches.
export function useUpdateProfile() {
  const queryClient = useQueryClient()
  return useMutation<CurrentUser, Error, UpdateProfileRequest>({
    mutationFn: (req) => updateProfile(req),
    onSuccess: (user) => {
      queryClient.setQueryData(authKeys.currentUser(), user)
      queryClient.invalidateQueries({ queryKey: authKeys.all })
    },
  })
}

// Profile photo mutations (#1382). Both write the new avatar_url straight into
// the cached user, so the sidebar and the profile pages switch at once, and
// refetch the member lists, whose rows carry their own signed URLs.
export function useUploadAvatar() {
  const queryClient = useQueryClient()
  return useMutation<AvatarUploadResponse, Error, File>({
    mutationFn: (file) => uploadAvatar(file),
    onSuccess: (result) => {
      queryClient.setQueryData<CurrentUser>(authKeys.currentUser(), (user) =>
        user ? { ...user, avatar_path: result.avatar_path, avatar_url: result.avatar_url } : user
      )
      queryClient.invalidateQueries({ queryKey: [...groupKeys.all, "members"] })
    },
  })
}

export function useRemoveAvatar() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, void>({
    mutationFn: () => removeAvatar(),
    onSuccess: () => {
      queryClient.setQueryData<CurrentUser>(authKeys.currentUser(), (user) =>
        user ? { ...user, avatar_path: undefined, avatar_url: undefined } : user
      )
      queryClient.invalidateQueries({ queryKey: [...groupKeys.all, "members"] })
    },
  })
}

// Changes the user's password. The backend invalidates every active
// session on success — call sites should treat the resolution as a
// "you are about to be logged out" cue (sign-out + /login redirect).
export function useChangePassword() {
  return useMutation<string, Error, ChangePasswordRequest>({
    mutationFn: (req) => changePassword(req),
  })
}

// useDeleteAccount permanently erases the signed-in user (#2147). The BE
// returns 204 on success and a dotted-code 422 on failure
// (auth.delete.invalid_password / .last_owner / .owns_content). We
// deliberately do NOT log out optimistically — on any error the user must
// stay signed in with the dialog open so they can correct the password or
// read the blocking-reason banner. A failed deletion can already have taken
// groups along, so the group list is read again after an error. The call site
// (DeleteAccountDialog) is responsible for the logout() + /login redirect
// once the 204 resolves, since by then the BE has already revoked the
// session server-side.
export function useDeleteAccount() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, { password: string }>({
    mutationFn: ({ password }) => deleteAccount(password),
    onError: () => {
      queryClient.invalidateQueries({ queryKey: groupKeys.list() })
    },
  })
}

// --- MFA management hooks ------------------------------------------------

// useMFAStatus reads the user's enrollment state. SettingsPage uses it
// to flip the Active/Inactive badge in the Privacy & Security row.
// Cached alongside the user via `authKeys.mfaStatus()` so disable /
// regenerate / enroll mutations can invalidate it surgically.
export function useMFAStatus() {
  return useQuery<MFAStatus>({
    queryKey: authKeys.mfaStatus(),
    queryFn: ({ signal }) => getMFAStatus(signal),
  })
}

// useStartMFASetup mints a fresh TOTP secret. The mutation deliberately
// does NOT invalidate the status query — Setup leaves the row in an
// `enrollment_in_progress` state that Verify completes.
export function useStartMFASetup() {
  return useMutation<MFASetupBody, Error, void>({
    mutationFn: () => startMFASetup(),
  })
}

// useVerifyMFASetup completes enrollment and returns the issued backup
// codes. We invalidate the status query so the SettingsPage row re-reads
// and flips to Active.
export function useVerifyMFASetup() {
  const queryClient = useQueryClient()
  return useMutation<string[], Error, string>({
    mutationFn: (code) => verifyMFASetup(code),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: authKeys.mfaStatus() })
    },
  })
}

// useDisableMFA wipes the row after password + code reverification.
// Same invalidation strategy as Verify.
export function useDisableMFA() {
  const queryClient = useQueryClient()
  return useMutation<void, Error, DisableMFARequest>({
    mutationFn: (req) => disableMFA(req),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: authKeys.mfaStatus() })
    },
  })
}

// useRegenerateMFABackupCodes mints a fresh set, invalidating any
// previously-issued unused codes. Returns the new codes for the page
// to show once.
export function useRegenerateMFABackupCodes() {
  const queryClient = useQueryClient()
  return useMutation<string[], Error, string>({
    mutationFn: (code) => regenerateMFABackupCodes(code),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: authKeys.mfaStatus() })
    },
  })
}
