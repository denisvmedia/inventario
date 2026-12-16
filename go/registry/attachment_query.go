package registry

// AttachmentQuery searches for a file to attach. TagLabels maps file tag
// slugs to their display labels in the current group.
type AttachmentQuery struct {
	Search    string
	TagLabels map[string]string
}
