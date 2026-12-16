package registry

// AttachmentQuery searches for a file to attach. TagSlugs holds the group's
// file tag slugs whose display labels match Search.
type AttachmentQuery struct {
	Search   string
	TagSlugs []string
}
