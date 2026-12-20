# Verify the Paperless-ngx delivery recipe

Run the check from an Inventario checkout with Docker Compose and OpenSSL
available.

```bash
./scripts/paperless-recipe/check.sh
```

The script uses the `remote-dev-container` Docker context by default. Set
`PAPERLESS_RECIPE_DOCKER_CONTEXT` to choose another context. It builds
Inventario from the checkout and starts it with an in-memory database and
the seed endpoint. The script starts Paperless-ngx and Redis on the same
isolated Compose network. It uses named volumes and publishes no ports.
The test PDF has an embedded text layer. Paperless-ngx reads the original
without running OCR or generating an archive. The script removes its
containers, volumes, network and Inventario image on exit.

The tested image is `ghcr.io/paperless-ngx/paperless-ngx:3.6.2`, pinned to
the OCI index digest
`sha256:c73251886e7a45378371a3995a8dd29868e2e0473b02caf8c1da40f24df52628`.
The probe creates documents and workflows through their APIs. It executes
the Manual trigger through Paperless-ngx's `POST /api/documents/bulk_edit/`
action `run_workflow`. An HTTP listener in the Paperless container
records the webhook payload and forwards delivery cases to Inventario with
a token scoped to document delivery for the test group.

## Checks and results on 3.6.2

| Check | Expected and observed result |
| --- | --- |
| **Document Added**, form parameters and Include document | Paperless sends a multipart request with the PDF in `file`. Inventario answers 201 and creates a draft with one attached file. |
| **Manual**, JSON without an attachment | Paperless sends the fields as JSON. Inventario answers 201 and creates a separate reference draft with no attached file. |
| Monetary custom field | `EUR12.30` reaches the webhook unchanged. The draft's amount is `12.30` and its currency is `EUR`. |
| Date custom field | The value arrives as `YYYY-MM-DD` and fills the draft's warranty end date. |
| String and long-text custom fields | `A-0042` becomes the draft's serial number. Slashes and colons in the notes became dashes, the line break was removed, and the result was limited to 255 characters. Paperless performs those transformations before sending the text. |
| Paperless document type | The original PDF receives the Warranty tag, which appears in the group's tag catalog. The PDF remains in the Documents file category. |
| JSON and Include document both enabled | The request carries the PDF without the parameters. |
| Invalid date sent through the forwarding listener | Inventario answers 422. Paperless makes four attempts in total. |
| Successful delivery with its response withheld for up to seven seconds | Inventario creates the draft. Paperless closes its connection before the listener sends a response. It makes no retry. |
| **Document Updated** removes the tag used by its trigger | The document loses the tag and the webhook fires once. |
| `doc_url` with and without `PAPERLESS_URL` | With the setting, the webhook sends an absolute document URL. With the variable absent, it sent `None/documents/1/` in this run. Omit `source_url` in that case. |

This script uses synthetic documents and exercises webhook delivery and
template rendering.

## Separate document identity check on 3.6.2

The same pinned image with SQLite assigned IDs 1 and 2 to two synthetic PDFs.
After moving document 2 to Trash and permanently removing it, the exporter
archived document 1. The original database assigned ID 3 to the next upload.
In a fresh database, the importer restored document 1 with ID 1. The next
database insert received ID 2. Thus a clean import can reuse a deleted ID even
when the original database kept incrementing its IDs. If the server address
stays the same, an old reference to document 2 can open a different document.
See the [versioned importer](https://github.com/paperless-ngx/paperless-ngx/blob/v3.6.2/src/documents/management/commands/document_importer.py).
