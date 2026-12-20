package types

import "time"

const INBDocumentReferencesMember = "files/_document_references.json"

// INBDocumentReferences carries each reference once. Item IDs are archive
// UUIDs. The normalized URL is the reference's identity in the new group.
type INBDocumentReferences struct {
	References []INBDocumentReference `json:"references"`
}

type INBDocumentReference struct {
	URL          string   `json:"url"`
	Title        string   `json:"title"`
	CommodityIDs []string `json:"commodityIds"`
	CreatedAt    string   `json:"createdAt,omitempty"`
	UpdatedAt    string   `json:"updatedAt,omitempty"`
}

func (r INBDocumentReference) Timestamps() (createdAt, updatedAt time.Time, err error) {
	createdAt, err = parseInbTimestamp(r.CreatedAt)
	if err != nil {
		return time.Time{}, time.Time{}, err
	}
	updatedAt, err = parseInbTimestamp(r.UpdatedAt)
	return createdAt, updatedAt, err
}
