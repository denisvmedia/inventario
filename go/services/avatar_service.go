package services

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"image"
	_ "image/gif" // registers the GIF decoder for image.Decode
	"image/jpeg"
	_ "image/png" // registers the PNG decoder for image.Decode
	"io"
	"path"
	"strconv"
	"strings"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"gocloud.dev/blob"
	_ "golang.org/x/image/webp" // registers the WebP decoder for image.Decode

	"go.5x5.cz/inventario/internal/blobkeys"
	"go.5x5.cz/inventario/internal/mimekit"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services/imageprocessor"
)

const (
	// AvatarMaxUploadBytes caps what will be read from an upload. The mock's
	// hint says 2 MB and this is that number; a 512px JPEG is a few tens of KB,
	// so the cap is about refusing a hostile body rather than a large photo.
	AvatarMaxUploadBytes int64 = 2 << 20
	// AvatarSize is the stored edge length. Rendered at 64px in the profile and
	// 32px in member lists, 512 leaves room for a high-density display without
	// storing originals.
	AvatarSize = 512
	// avatarMaxPixels bounds the DECODED image, which the byte cap does not: a
	// 2 MB PNG of one flat colour can carry 30000x30000 pixels, and decoding it
	// asks for gigabytes of RGBA before anything is scaled down. 64 megapixels
	// is far past any camera a profile photo comes from and far below the size
	// that hurts.
	avatarMaxPixels = 64 << 20
	// avatarContentType is what every stored avatar is, whatever arrived:
	// decoding to an image and re-encoding normalises the format.
	avatarContentType = "image/jpeg"
	avatarExt         = ".jpg"
)

// avatarUploadContentTypes is what an upload may be. It is narrower than
// mimekit.ImageContentTypes() on purpose, and narrower than what image.Decode
// would accept: the profile page promises "JPG, PNG or WebP", so a GIF is
// refused with that reason rather than failing later in the decoder with a
// message about an unknown format. An animated PNG sniffs as its own type
// (image/vnd.mozilla.apng) and is refused here too.
var avatarUploadContentTypes = []string{"image/jpeg", "image/png", "image/webp"}

// AvatarService stores and removes user profile photos (#1382).
//
// Everything that arrives is decoded, center-cropped, scaled and re-encoded as
// JPEG. That is not only about size: decoding to an image.Image drops every
// metadata block the file carried, so the EXIF GPS tag a phone camera writes
// cannot survive into a photo other group members can fetch. Re-encoding is the
// EXIF strip, rather than a separate step that could be forgotten.
type AvatarService struct {
	factorySet     *registry.FactorySet
	uploadLocation string
	processor      *imageprocessor.ImageProcessor
}

// NewAvatarService constructs the service.
func NewAvatarService(factorySet *registry.FactorySet, uploadLocation string) *AvatarService {
	return &AvatarService{
		factorySet:     factorySet,
		uploadLocation: uploadLocation,
		processor:      imageprocessor.NewDefault(),
	}
}

// Store reads an uploaded image, normalises it and records it as the user's
// avatar, returning the stored key.
//
// The previous avatar is deleted after the new one is recorded, in that order:
// a failure between the two leaves an unreferenced object, which costs storage,
// while the other order would leave the row pointing at an object that is gone.
func (s *AvatarService) Store(ctx context.Context, userID string, src io.Reader) (string, error) {
	if userID == "" {
		return "", errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "UserID"))
	}

	user, err := s.factorySet.UserRegistry.Get(ctx, userID)
	if err != nil {
		return "", errxtrace.Wrap("failed to load the user", err)
	}

	encoded, err := s.normalize(src)
	if err != nil {
		return "", err
	}

	// The revision keeps the key readable and ordered; the random suffix keeps
	// two concurrent uploads for the same user off the same key. Without it both
	// read the same revision, compute the same name and overwrite each other,
	// and whichever row update lands last decides which of the two images the
	// other one's key now points at.
	//
	// The cost is a possible orphan: the upload whose row update loses leaves an
	// object nothing references. That is storage, and the alternative is serving
	// the wrong person's photo.
	suffix, err := avatarKeySuffix()
	if err != nil {
		return "", err
	}
	key := avatarKey(user.TenantID, userID, nextAvatarRevision(user.AvatarPath), suffix)
	if err := s.write(ctx, key, encoded); err != nil {
		return "", err
	}

	previous := user.AvatarPath
	user.AvatarPath = &key
	if _, err := s.factorySet.UserRegistry.UpdateFields(ctx, *user, registry.UserFieldAvatarPath); err != nil {
		// The object is written but unreferenced. Remove it rather than leaving
		// litter behind a failure the caller will retry.
		s.deleteQuietly(ctx, key)
		return "", errxtrace.Wrap("failed to record the avatar", err)
	}
	if previous != nil && *previous != "" && *previous != key {
		s.deleteQuietly(ctx, *previous)
	}
	return key, nil
}

// Remove clears the user's avatar and deletes the stored object. It is
// idempotent: a user with no avatar is not an error.
func (s *AvatarService) Remove(ctx context.Context, userID string) error {
	if userID == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "UserID"))
	}

	user, err := s.factorySet.UserRegistry.Get(ctx, userID)
	if err != nil {
		return errxtrace.Wrap("failed to load the user", err)
	}
	if user.AvatarPath == nil || *user.AvatarPath == "" {
		return nil
	}

	previous := *user.AvatarPath
	user.AvatarPath = nil
	if _, err := s.factorySet.UserRegistry.UpdateFields(ctx, *user, registry.UserFieldAvatarPath); err != nil {
		return errxtrace.Wrap("failed to clear the avatar", err)
	}
	s.deleteQuietly(ctx, previous)
	return nil
}

// Open returns the stored avatar for reading, along with its content type.
func (s *AvatarService) Open(ctx context.Context, userID string) (io.ReadCloser, string, error) {
	user, err := s.factorySet.UserRegistry.Get(ctx, userID)
	if err != nil {
		return nil, "", errxtrace.Wrap("failed to load the user", err)
	}
	return s.OpenUserAvatar(ctx, user)
}

// OpenUserAvatar returns the avatar of a user the caller has already loaded,
// along with its content type. The key comes from the user row, never from the
// caller, so this cannot be pointed at another object in the bucket.
func (s *AvatarService) OpenUserAvatar(ctx context.Context, user *models.User) (io.ReadCloser, string, error) {
	if user == nil || user.AvatarPath == nil || *user.AvatarPath == "" {
		userID := ""
		if user != nil {
			userID = user.ID
		}
		return nil, "", errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Avatar", "user_id", userID))
	}

	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return nil, "", errxtrace.Wrap("failed to open bucket", err)
	}
	reader, err := b.NewReader(ctx, *user.AvatarPath, nil)
	if err != nil {
		_ = b.Close()
		return nil, "", errxtrace.Wrap("failed to read the avatar", err)
	}
	// The bucket outlives the reader, so it is closed with it.
	return &bucketBoundReader{ReadCloser: reader, bucket: b}, avatarContentType, nil
}

// bucketBoundReader closes the bucket the reader came from.
type bucketBoundReader struct {
	io.ReadCloser
	bucket *blob.Bucket
}

func (r *bucketBoundReader) Close() error {
	err := r.ReadCloser.Close()
	if closeErr := r.bucket.Close(); err == nil {
		err = closeErr
	}
	return err
}

var (
	// ErrAvatarNotAnImage is returned when the upload is not one of the image
	// types the avatar endpoints accept, or is not decodable as one.
	ErrAvatarNotAnImage = errors.New("avatar: not a supported image")
	// ErrAvatarTooLarge is returned when the upload exceeds AvatarMaxUploadBytes.
	ErrAvatarTooLarge = errors.New("avatar: image is too large")
	// ErrAvatarAnimated is returned for an animated WebP. A profile photo is a
	// still picture: moving ones are a constant distraction in a member list.
	ErrAvatarAnimated = errors.New("avatar: animated images are not supported")
)

// normalize reads at most AvatarMaxUploadBytes, checks that the bytes really are
// an image of an accepted type, and returns a square JPEG.
//
// The type comes from sniffing the content, never from the client's declared
// content type or the filename: both are attacker-chosen, and the whole point of
// the check is to refuse what is not an image.
func (s *AvatarService) normalize(src io.Reader) ([]byte, error) {
	// The MIMEReader sniffs the content and refuses anything outside the avatar
	// allowlist, the same gate the file uploads use. The declared content type
	// and the filename decide nothing: both are attacker-chosen.
	//
	// The decode below would also reject most non-images, so this is not the
	// only line of defence — what it adds is refusing a format we decline to
	// accept even though Go can read it, and saying so before spending a decode
	// on a body that was never going to be stored.
	//
	// One byte past the cap, so a body exactly at the limit is accepted and one
	// over it is refused rather than silently truncated into a broken image.
	limited := io.LimitReader(src, AvatarMaxUploadBytes+1)
	raw, err := io.ReadAll(mimekit.NewMIMEReader(limited, avatarUploadContentTypes))
	switch {
	case errors.Is(err, mimekit.ErrInvalidContentType):
		return nil, ErrAvatarNotAnImage
	case err != nil:
		return nil, errxtrace.Wrap("failed to read the upload", err)
	}
	if int64(len(raw)) > AvatarMaxUploadBytes {
		return nil, errxtrace.Wrap(fmt.Sprintf("avatar exceeds %d bytes", AvatarMaxUploadBytes), ErrAvatarTooLarge)
	}
	if isAnimatedWebP(raw) {
		// The WebP decoder would refuse it too, but with a message about an
		// invalid format; this says why.
		return nil, ErrAvatarAnimated
	}

	// The header comes first, so the dimensions can be refused before the
	// pixels are allocated. Decoding and then measuring would be too late: the
	// allocation is the thing being avoided.
	config, _, err := image.DecodeConfig(bytes.NewReader(raw))
	if err != nil {
		return nil, errxtrace.Wrap("failed to read the image header", ErrAvatarNotAnImage)
	}
	if config.Width <= 0 || config.Height <= 0 {
		return nil, errxtrace.Wrap("image has no area", ErrAvatarNotAnImage)
	}
	if int64(config.Width)*int64(config.Height) > avatarMaxPixels {
		return nil, errxtrace.Wrap(
			fmt.Sprintf("image is %dx%d, over the %d pixel limit", config.Width, config.Height, avatarMaxPixels),
			ErrAvatarTooLarge)
	}

	decoded, _, err := image.Decode(bytes.NewReader(raw))
	if err != nil {
		// Sniffed as an image but undecodable: a truncated or malformed file.
		return nil, errxtrace.Wrap("failed to decode the image", ErrAvatarNotAnImage)
	}

	// The EXIF orientation is applied to the pixels because the re-encode
	// below drops the tag with the rest of the metadata: without this a photo
	// taken with the phone held upright comes out on its side. It is applied
	// after the crop and scale, on 512px instead of the full photo, which gives
	// the same picture: all eight orientations map a centered square onto
	// itself.
	square := s.processor.CropSquare(decoded, AvatarSize)
	square = imageprocessor.Orient(square, imageprocessor.JPEGOrientation(raw))

	var out bytes.Buffer
	if err := jpeg.Encode(&out, square, &jpeg.Options{Quality: 90}); err != nil {
		return nil, errxtrace.Wrap("failed to encode the avatar", err)
	}
	return out.Bytes(), nil
}

// isAnimatedWebP reports whether raw is a WebP whose extended header (VP8X)
// sets the animation flag.
func isAnimatedWebP(raw []byte) bool {
	const animationFlag = 1 << 1
	return len(raw) >= 21 &&
		string(raw[0:4]) == "RIFF" && string(raw[8:12]) == "WEBP" && string(raw[12:16]) == "VP8X" &&
		raw[20]&animationFlag != 0
}

// AvatarVersion returns the part of a stored key that changes with every
// upload ("3-a1b2c3d4e5f6" for "t/<tenant>/avatars/<user>/3-a1b2c3d4e5f6.jpg").
// Signed avatar URLs carry it, so a replaced photo gets a new URL and a URL's
// bytes never change.
func AvatarVersion(key string) string {
	return strings.TrimSuffix(path.Base(key), avatarExt)
}

func (s *AvatarService) write(ctx context.Context, key string, data []byte) error {
	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()

	w, err := b.NewWriter(ctx, key, &blob.WriterOptions{ContentType: avatarContentType})
	if err != nil {
		return errxtrace.Wrap("failed to open the avatar for writing", err)
	}
	if _, err := w.Write(data); err != nil {
		_ = w.Close()
		return errxtrace.Wrap("failed to write the avatar", err)
	}
	if err := w.Close(); err != nil {
		return errxtrace.Wrap("failed to finish writing the avatar", err)
	}
	return nil
}

// DeleteStored removes a stored avatar object without touching any user row.
// Account deletion calls it after the row is gone, with the key the row held,
// and a tenant move calls it for the photo the user no longer points at. A key
// that is not an avatar key is ignored, so a caller cannot use this to delete
// other objects in the bucket.
func (s *AvatarService) DeleteStored(ctx context.Context, key string) {
	if !blobkeys.IsAvatarBlobKey(key) {
		return
	}
	s.deleteQuietly(ctx, key)
}

// CheckStored reports whether the stored avatar key is in this service's
// upload location. It returns registry.ErrNotFound when the bucket opens but
// has no such object, which is what a wrong upload location looks like.
func (s *AvatarService) CheckStored(ctx context.Context, key string) error {
	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()
	exists, err := b.Exists(ctx, key)
	if err != nil {
		return errxtrace.Wrap("failed to look up the avatar", err)
	}
	if !exists {
		return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Avatar", "key", key))
	}
	return nil
}

// CopyToTenant copies the user's profile photo into tenantID's storage and
// returns the new key, or nil when the user has no photo. It changes no user
// row: the tenant move stores the key with the move, and the caller deletes
// the copy when the move does not happen and the original when it does.
func (s *AvatarService) CopyToTenant(ctx context.Context, user *models.User, tenantID string) (*string, error) {
	if user == nil || user.AvatarPath == nil || *user.AvatarPath == "" {
		return nil, nil
	}
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}
	suffix, err := avatarKeySuffix()
	if err != nil {
		return nil, err
	}
	key := avatarKey(tenantID, user.ID, nextAvatarRevision(user.AvatarPath), suffix)

	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return nil, errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()
	if err := b.Copy(ctx, key, *user.AvatarPath, nil); err != nil {
		return nil, errxtrace.Wrap("failed to copy the avatar", err)
	}
	return &key, nil
}

// deleteQuietly removes an object and logs nothing on failure beyond the error
// the caller may ignore: an avatar left behind is storage, not a fault the user
// should see.
func (s *AvatarService) deleteQuietly(ctx context.Context, key string) {
	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return
	}
	defer b.Close()
	_ = b.Delete(ctx, key)
}

// avatarKey builds the stored key for a revision, in the storage of the
// user's tenant.
func avatarKey(tenantID, userID string, revision int, suffix string) string {
	return blobkeys.BuildAvatarBlobKey(tenantID, userID, strconv.Itoa(revision)+"-"+suffix+avatarExt)
}

// avatarKeySuffix returns the per-upload component of a key.
func avatarKeySuffix() (string, error) {
	var b [6]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", errxtrace.Wrap("failed to generate an avatar key", err)
	}
	return hex.EncodeToString(b[:]), nil
}

// nextAvatarRevision reads the revision out of the current key and returns the
// next one, starting at 1 when there is no current avatar or its key does not
// carry a number.
//
// Deriving it from the key rather than storing a counter keeps the two from
// disagreeing: the key is the only thing that has to be unique.
func nextAvatarRevision(current *string) int {
	if current == nil {
		return 1
	}
	base := strings.TrimSuffix(path.Base(*current), avatarExt)
	// The suffix is everything after the first dash; keys written before it
	// existed have none, and Atoi then reads the whole base.
	if dash := strings.Index(base, "-"); dash >= 0 {
		base = base[:dash]
	}
	revision, err := strconv.Atoi(base)
	if err != nil || revision < 1 {
		return 1
	}
	return revision + 1
}
