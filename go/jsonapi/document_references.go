package jsonapi

import (
	"errors"
	"net/http"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

const documentReferenceType = "document_references"

type DocumentReferenceAttributes struct {
	models.DocumentReference
	CommodityIDs []string `json:"commodity_ids"`
}

type DocumentReferenceResource struct {
	ID         string                      `json:"id"`
	Type       string                      `json:"type" enums:"document_references"`
	Attributes DocumentReferenceAttributes `json:"attributes"`
}

type DocumentReferenceResponse struct {
	Data DocumentReferenceResource `json:"data"`
}

type DocumentReferencesResponse struct {
	Data []DocumentReferenceResource `json:"data"`
	Meta *DocumentReferencesMeta     `json:"meta,omitempty"`
}

type DocumentReferencesMeta struct {
	LinkedItems map[string]LinkedItemSummary `json:"linked_items"`
}

type DocumentReferencePreviewResponse struct {
	Meta DocumentReferencePreview `json:"meta"`
}

type DocumentReferencePreview struct {
	Title       string `json:"title"`
	SourceName  string `json:"source_name"`
	LinkedItems int    `json:"linked_items"`
}

func NewDocumentReferenceResponse(ref registry.LinkedDocumentReference) DocumentReferenceResponse {
	return DocumentReferenceResponse{Data: documentReferenceResource(ref)}
}

func NewDocumentReferencesResponse(refs []registry.LinkedDocumentReference) DocumentReferencesResponse {
	data := make([]DocumentReferenceResource, len(refs))
	for i, ref := range refs {
		data[i] = documentReferenceResource(ref)
	}
	return DocumentReferencesResponse{Data: data}
}

func documentReferenceResource(ref registry.LinkedDocumentReference) DocumentReferenceResource {
	return DocumentReferenceResource{
		ID: ref.Reference.ID, Type: documentReferenceType,
		Attributes: DocumentReferenceAttributes{DocumentReference: *ref.Reference, CommodityIDs: ref.CommodityIDs},
	}
}

type AttachDocumentReferenceRequest struct {
	Data *AttachDocumentReferenceData `json:"data"`
}

type AttachDocumentReferenceData struct {
	Type       string                            `json:"type" enums:"document_references"`
	Attributes AttachDocumentReferenceAttributes `json:"attributes"`
}

type AttachDocumentReferenceAttributes struct {
	URL   string `json:"url" maxLength:"2048" binding:"required"`
	Title string `json:"title,omitempty" maxLength:"255"`
}

func (p *AttachDocumentReferenceRequest) Bind(_ *http.Request) error {
	if p.Data == nil || p.Data.Type != documentReferenceType {
		return errors.New("data must have type document_references")
	}
	return nil
}

type RenameDocumentReferenceRequest struct {
	Data *RenameDocumentReferenceData `json:"data"`
}

type RenameDocumentReferenceData struct {
	ID         string                            `json:"id,omitempty"`
	Type       string                            `json:"type" enums:"document_references"`
	Attributes RenameDocumentReferenceAttributes `json:"attributes"`
}

type RenameDocumentReferenceAttributes struct {
	Title string `json:"title" maxLength:"255" binding:"required"`
}

func (p *RenameDocumentReferenceRequest) Bind(_ *http.Request) error {
	if p.Data == nil || p.Data.Type != documentReferenceType {
		return errors.New("data must have type document_references")
	}
	return nil
}
