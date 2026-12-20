package models

// ScanDeliveredDocumentsKey controls whether eligible external deliveries
// enter the group's AI scan queue. A missing setting leaves scanning off.
const ScanDeliveredDocumentsKey = "scan_delivered_documents"

func (gs GroupSettings) ScanDeliveredDocuments() bool {
	enabled, _ := gs[ScanDeliveredDocumentsKey].(bool)
	return enabled
}
