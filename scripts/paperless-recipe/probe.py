"""Exercise the pinned release via its API and real workflow webhooks."""

import json
import os
import select
import socket
import sys
import threading
import time
import uuid
from collections import defaultdict
from decimal import Decimal
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

PAPERLESS = "http://localhost:8000"
INVENTARIO = "http://inventario:3333/api/v1"
PUBLIC_PAPERLESS = "https://paperless.example.test"
RECEIVER = "http://paperless:9090"
MANUAL = 5
DOCUMENT_ADDED = 2
DOCUMENT_UPDATED = 3
WEBHOOK = 4
REMOVAL = 2
FIXTURE_TITLE = "Inventory recipe drill"
PURCHASE_DATE = "2026-03-14"
WARRANTY_DATE = "2028-07-14"
PRICE = "EUR12.30"
NOTES = "Serial / bay: 4\n" + "x" * 280


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, new_url):
        raise HTTPError(req.full_url, code, msg, headers, fp)


# Requests carry credentials for the Compose services. Keep the connection
# direct and treat a redirect as a response from the original service.
OPENER = build_opener(ProxyHandler({}), NoRedirect())


def require(condition, label):
    if not condition:
        raise RuntimeError(label)


def exchange(method, url, headers=None, data=None, timeout=15):
    headers = dict(headers or {})
    if isinstance(data, dict):
        data = json.dumps(data).encode()
        headers.setdefault("Content-Type", "application/json")
    request = Request(url, method=method, headers=headers, data=data)
    try:
        with OPENER.open(request, timeout=timeout) as response:
            return response.status, response.read()
    except HTTPError as error:
        with error:
            return error.code, error.read()


def api(method, url, headers=None, data=None):
    status, body = exchange(method, url, headers, data)
    # API error bodies can echo a webhook header. Report only method/path/status.
    require(200 <= status < 300, f"{method} {urlparse(url).path}: HTTP {status}")
    return json.loads(body) if body else None


def wait_for(label, query, timeout=70):
    stop = time.monotonic() + timeout
    while time.monotonic() < stop:
        result = query()
        if result:
            return result
        time.sleep(0.25)
    raise RuntimeError(f"Timed out waiting for {label}")


def ready(url, statuses=(200,)):
    try:
        status, _ = exchange("GET", url, timeout=3)
        return status in statuses
    except (TimeoutError, URLError):
        return False


def test_pdf():
    # A standalone, synthetic, one-page PDF with a text layer and correct xref.
    stream = b"BT /F1 14 Tf 50 700 Td (Synthetic invoice for an inventory test) Tj ET"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R"
        b" /Resources << /Font << /F1 5 0 R >> >> >>",
        f"<< /Length {len(stream)} >>\nstream\n".encode() + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    document = bytearray(b"%PDF-1.4\n")
    offsets = []
    for number, content in enumerate(objects, 1):
        offsets.append(len(document))
        document.extend(f"{number} 0 obj\n".encode() + content + b"\nendobj\n")
    xref = len(document)
    document.extend(f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode())
    for offset in offsets:
        document.extend(f"{offset:010d} 00000 n \n".encode())
    document.extend(f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\n"
                    f"startxref\n{xref}\n%%EOF\n".encode())
    return bytes(document)


def upload(paperless, tag, fields, document_type):
    boundary = uuid.uuid4().hex
    parts = []
    for key, value in {
        "title": FIXTURE_TITLE,
        "tags": str(tag),
        "created": f"{PURCHASE_DATE}T12:00:00Z",
        "document_type": str(document_type),
        "custom_fields": json.dumps(fields),
    }.items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"'
                     f"\r\n\r\n{value}\r\n".encode())
    parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="document"; '
                 f'filename="test-invoice.pdf"\r\nContent-Type: application/pdf\r\n\r\n'.encode())
    body = b"".join(parts) + test_pdf() + f"\r\n--{boundary}--\r\n".encode()
    paperless("POST", "/documents/post_document/", body,
              {"Content-Type": f"multipart/form-data; boundary={boundary}"})


def payload(content_type, body):
    if content_type.startswith("application/json"):
        return json.loads(body), False
    message = BytesParser(policy=policy.default).parsebytes(
        f"Content-Type: {content_type}\r\n\r\n".encode() + body
    )
    fields = {}
    found_file = False
    for part in message.iter_parts():
        name = part.get_param("name", header="content-disposition")
        if part.get_filename():
            found_file |= name == "file" and part.get_payload(decode=True).startswith(b"%PDF-")
        else:
            fields[name] = part.get_content()
    return fields, found_file


class Receiver(ThreadingHTTPServer):
    def __init__(self):
        super().__init__(("0.0.0.0", 9090), Webhook)
        self.traces = defaultdict(list)
        self.forward_url = None
        self.sender_timed_out = threading.Event()

    def await_requests(self, check, count=1):
        def find():
            traces = self.traces[check]
            return list(traces) if len(traces) >= count else None

        return wait_for(check, find)


class Webhook(BaseHTTPRequestHandler):
    def do_POST(self):
        check = self.path.removeprefix("/")
        count = int(self.headers.get("Content-Length", "0"))
        if not 0 < count <= 1 << 20:
            self.send_error(400)
            return
        body = self.rfile.read(count)
        media = self.headers.get("Content-Type", "")
        fields, file = payload(media, body)
        result = None
        status = 200
        if check in {"copy", "reference", "error", "timeout"} and self.server.forward_url:
            status, response = exchange("POST", self.server.forward_url, {
                "Authorization": self.headers.get("Authorization", ""),
                "Content-Type": media,
            }, body)
            if status in {200, 201}:
                result = json.loads(response)["data"]
        self.server.traces[check].append((status, fields, file, result))
        if check == "timeout" and self.wait_for_sender_to_leave():
            return
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *_):
        pass

    def wait_for_sender_to_leave(self):
        # Withhold the HTTP response. Confirm the sender closed the
        # connection before the delayed reply would have gone out.
        readable, _, _ = select.select([self.connection], [], [], 7)
        if not readable:
            return False
        try:
            closed = self.connection.recv(1, socket.MSG_PEEK) == b""
        except ConnectionResetError:
            closed = True
        if closed:
            self.server.sender_timed_out.set()
        return closed


def paperless_api():
    wait_for("Paperless-ngx", lambda: ready(f"{PAPERLESS}/api/documents/", (200, 401, 403)), timeout=300)
    token = api("POST", f"{PAPERLESS}/api/token/", data={
        "username": os.environ["PAPERLESS_ADMIN_USER"],
        "password": os.environ["PAPERLESS_ADMIN_PASSWORD"],
    })["token"]

    def call(method, path, data=None, headers=None):
        return api(method, f"{PAPERLESS}/api{path}", {"Authorization": f"Token {token}",
                                                   **(headers or {})}, data)

    return call


def inventario_api(receiver):
    wait_for("Inventario", lambda: ready("http://inventario:3334/readyz"), timeout=120)
    api("POST", f"{INVENTARIO}/seed")
    password = "TestPassword123"
    account = api("POST", f"{INVENTARIO}/auth/login", data={
        "email": "admin@test-org.com",
        "password": password,
    })
    headers = {"Authorization": f"Bearer {account['access_token']}",
               "X-CSRF-Token": account["csrf_token"]}
    group = api("GET", f"{INVENTARIO}/groups", headers)["data"][0]
    minted = api("POST", f"{INVENTARIO}/users/me/api-tokens", headers, {
        "name": "Paperless recipe check",
        "scope": "intake",
        "group_id": group["id"],
        "current_password": password,
    })
    group_url = f"{INVENTARIO}/g/{group['attributes']['slug']}"
    receiver.forward_url = f"{group_url}/intake"
    return group_url, headers, f"Bearer {minted['secret']}"


def workflow(paperless, case, trigger, params, *, token=None, attach=False, use_json=False,
             tag=None, remove_tag=None):
    trigger_fields = {"type": trigger}
    if tag is not None:
        trigger_fields["filter_has_tags"] = [tag]
    actions = [{"type": WEBHOOK, "webhook": {
        "url": f"{RECEIVER}/{case}",
        "use_params": True,
        "as_json": use_json,
        "include_document": attach,
        "params": params,
        "headers": {"Authorization": token} if token else {},
    }}]
    if remove_tag is not None:
        actions.insert(0, {"type": REMOVAL, "remove_tags": [remove_tag]})
    return paperless("POST", "/workflows/", {
        "name": f"Recipe check {case}", "enabled": True,
        "triggers": [trigger_fields], "actions": actions,
    })["id"]


def run_manual(paperless, workflow_id, document):
    paperless("POST", "/documents/bulk_edit/", {
        "documents": [document], "method": "run_workflow",
        "parameters": {"workflow": workflow_id, "filter_documents": True},
    })


def find_document(paperless):
    return wait_for("the imported document", lambda: next((
        row for row in paperless("GET", "/documents/?page_size=50")["results"]
        if row["title"] == FIXTURE_TITLE
    ), None))


def passed(label):
    print(f"PASS {label}", flush=True)


def check_draft(delivery, group_url, headers, files):
    require(delivery["state"] == "draft", "Expected an open delivery draft")
    draft = api("GET", f"{group_url}/drafts/{delivery['draft_id']}", headers)["data"]["attributes"]
    require(draft["title"] == FIXTURE_TITLE and draft["file_count"] == files,
            "Draft title or attached file count differs from the delivery")
    return draft


def check_with_url(receiver, paperless):
    group_url, headers, token = inventario_api(receiver)
    fields = {}
    for name, kind, value in [
        ("Price", "monetary", PRICE), ("Warranty until", "date", WARRANTY_DATE),
        ("Asset ID", "string", "A-0042"), ("Inventario notes", "longtext", NOTES),
    ]:
        field = paperless("POST", "/custom_fields/", {"name": name, "data_type": kind})
        fields[str(field["id"])] = value
    tag = paperless("POST", "/tags/", {"name": "inventario-home"})["id"]
    kind = paperless("POST", "/document_types/", {"name": "Warranty"})["id"]
    params = {
        "title": "{{doc_title}}", "document_id": "{{doc_id}}", "source_system": "paperless-ngx",
        "source_instance": "home", "source_name": "Paperless-ngx", "source_url": "{{doc_url}}",
        "purchase_date": "{{created}}",
        "amount": '{{ custom_fields | get_cf_value("Price", "") }}',
        "warranty_expires_at": '{{ custom_fields | get_cf_value("Warranty until", "") }}',
        "document_type": '{% if document_type == "Warranty" %}warranty{% endif %}',
        "serial_number": '{{ custom_fields | get_cf_value("Asset ID", "") }}',
        "notes": '{{ custom_fields | get_cf_value("Inventario notes", "") }}',
    }
    workflow(paperless, "copy", DOCUMENT_ADDED, params, token=token, attach=True, tag=tag)
    upload(paperless, tag, fields, kind)
    status, wire, file, result = receiver.await_requests("copy")[0]
    require(status == 201 and file and result, f"Expected a copied file and HTTP 201, got {status}")
    document = find_document(paperless)["id"]
    draft = check_draft(result["attributes"], group_url, headers, 1)
    passed("Document Added sends a copy and creates a draft with the original PDF")
    values = draft["values"]
    require(wire.get("amount") == PRICE
            and Decimal(str(values["original_price"])) == Decimal("12.30")
            and values["original_price_currency"] == "EUR", "Monetary custom field did not round-trip")
    passed("Monetary custom field EUR12.30 yields amount 12.30 and currency EUR")
    require(wire.get("purchase_date") == PURCHASE_DATE, "The document date did not round-trip")
    document_url = f"{PUBLIC_PAPERLESS}/documents/{document}/"
    require(wire.get("source_url") == document_url,
            "Configured PAPERLESS_URL did not reach the webhook")
    passed("Configured PAPERLESS_URL produces an absolute document link")

    require(wire.get("warranty_expires_at") == WARRANTY_DATE
            and values.get("warranty_expires_at") == WARRANTY_DATE, "Warranty end date did not round-trip")
    passed("Date custom field renders YYYY-MM-DD and fills in the warranty end date")
    require(wire.get("serial_number") == "A-0042"
            and values.get("serial_number") == "A-0042", "String custom field did not round-trip")
    notes = wire.get("notes", "")
    require(notes.startswith("Serial - bay- 4") and "\n" not in notes and len(notes) == 255,
            f"Unexpected long-text sanitization: prefix {notes[:20]!r}, length {len(notes)}")
    require(values.get("comments") == notes, "Sanitized notes did not reach the draft")
    passed("Serial number and sanitized notes reach the draft. Long text is limited to 255 characters")
    record = result["attributes"]
    attached = api("GET", f"{group_url}/files?linked_entity_type=draft&linked_entity_id={record['draft_id']}",
                   headers)["data"]
    require(len(attached) == 1 and attached[0]["id"] == record["file_id"]
            and attached[0]["tags"] == ["warranty"]
            and attached[0]["category"] == "documents", "The document kind did not tag the attached PDF")
    passed("A Paperless document type assigns the warranty tag to the original PDF")

    manual = workflow(paperless, "reference", MANUAL, {**params, "source_instance": "references"},
                      token=token, use_json=True, tag=tag)
    run_manual(paperless, manual, document)
    status, _, file, result = receiver.await_requests("reference")[0]
    require(status == 201 and not file and result, "The manual reference failed")
    require(result["attributes"].get("source_url") == document_url, "Delivery lost the source URL")
    reference = check_draft(result["attributes"], group_url, headers, 0)
    require(reference["values"].get("urls") == [document_url], "The reference draft lost its document link")
    passed("Manual trigger sends a JSON reference and creates a draft with no copy")

    mixed = workflow(paperless, "mixed", MANUAL, params, attach=True, use_json=True)
    run_manual(paperless, mixed, document)
    _, fields, file, _ = receiver.await_requests("mixed")[0]
    require(file and not fields, f"Expected a file without fields in the mixed webhook, got {sorted(fields)}")
    passed("JSON combined with Include document sends the file and drops the fields")

    invalid = workflow(paperless, "error", MANUAL, {**params, "purchase_date": "bad date"},
                       token=token, use_json=True)
    delayed = workflow(paperless, "timeout", MANUAL, {**params, "source_instance": "timeout-probe"},
                       token=token, use_json=True)
    run_manual(paperless, invalid, document)
    run_manual(paperless, delayed, document)
    errors = receiver.await_requests("error", 4)
    timeout = receiver.await_requests("timeout")[0]
    require(all(attempt[0] == 422 for attempt in errors), "The invalid date should get HTTP 422")
    require(timeout[0] == 201 and timeout[3], "Inventario did not process the delayed response")
    require(receiver.sender_timed_out.wait(8), "Paperless did not close the delayed connection")
    time.sleep(15)
    require(len(receiver.traces["error"]) == 4, "Expected one HTTP 422 attempt and three retries")
    require(len(receiver.traces["timeout"]) == 1, "The webhook retried a timeout")
    passed("HTTP 422 gets three retries. A response timeout gets no retry")

    loop_tag = paperless("POST", "/tags/", {"name": "recipe-update"})["id"]
    update = workflow(paperless, "update", DOCUMENT_UPDATED, params, tag=loop_tag, remove_tag=loop_tag)
    paperless("PATCH", f"/documents/{document}/", {"tags": [tag, loop_tag]})
    receiver.await_requests("update")
    wait_for("removal of the update tag", lambda: loop_tag not in
             paperless("GET", f"/documents/{document}/")["tags"])
    time.sleep(3)
    require(len(receiver.traces["update"]) == 1, "The workflow removal re-triggered itself")
    paperless("DELETE", f"/workflows/{update}/")
    passed("Document Updated removes its trigger tag without running itself again")


def check_without_url(receiver, paperless):
    document = find_document(paperless)["id"]
    manual = workflow(paperless, "relative-link", MANUAL, {"source_url": "{{doc_url}}"}, use_json=True)
    run_manual(paperless, manual, document)
    _, fields, _, _ = receiver.await_requests("relative-link")[0]
    value = fields.get("source_url", "")
    require(value.endswith(f"/documents/{document}/") and not urlparse(value).scheme,
            f"Expected a nonabsolute link without PAPERLESS_URL, got {value!r}")
    passed(f"Without PAPERLESS_URL, doc_url renders {value!r}, which is not an absolute URL")


def main():
    with Receiver() as receiver:
        serve = threading.Thread(target=receiver.serve_forever, daemon=True)
        serve.start()
        try:
            paperless = paperless_api()
            check = {"with-url": check_with_url, "without-url": check_without_url}[sys.argv[1]]
            check(receiver, paperless)
        finally:
            receiver.shutdown()
            serve.join()


if __name__ == "__main__":
    main()
