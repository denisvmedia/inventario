import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { describe, expect, it } from "vitest"

import { LinkedDocuments } from "@/components/files/LinkedDocuments"
import { documentReferenceScenario } from "@/test/handlers/documentReferences"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const slug = "home"
const itemId = "drill"
const address = "https://paperless.example/documents/117/"
const invoice = {
  id: "reference-117",
  type: "document_references" as const,
  attributes: {
    url: address,
    title: "Hardware invoice",
    source_name: "Paperless-ngx",
    commodity_ids: [itemId, "lamp"],
  },
}
const linkedItems = {
  drill: { name: "Drill" },
  lamp: { name: "Desk lamp" },
}

function renderList(canEdit = true) {
  return renderWithProviders({
    children: <LinkedDocuments slug={slug} commodityId={itemId} canEdit={canEdit} />,
  })
}

describe("linked documents", () => {
  it("shows links and other items to viewers without edit actions", async () => {
    server.use(...documentReferenceScenario(slug, [invoice], linkedItems))
    renderList(false)
    const linked = await screen.findByRole("link", { name: /Hardware invoice/ })
    expect(linked).toHaveAttribute("href", address)
    expect(linked).toHaveAttribute("target", "_blank")
    expect(linked).toHaveAttribute("rel", "noreferrer noopener")
    expect(screen.getByText("Paperless-ngx")).toBeInTheDocument()
    expect(screen.getByText("Also on")).toBeInTheDocument()
    expect(screen.getByRole("link", { name: "Desk lamp" })).toHaveAttribute(
      "href",
      "/g/home/commodities/lamp"
    )
    expect(screen.queryByRole("button", { name: "Link a document" })).not.toBeInTheDocument()
    expect(screen.queryByRole("button", { name: /Actions for/ })).not.toBeInTheDocument()
  })

  it("previews and links a new document", async () => {
    server.use(...documentReferenceScenario(slug))
    const user = userEvent.setup()
    renderList()
    await user.click(screen.getByRole("button", { name: "Link a document" }))
    const dialog = within(screen.getByRole("dialog"))
    await user.type(dialog.getByLabelText("Document address"), address)
    expect(await dialog.findByText("Paperless-ngx document 117")).toBeInTheDocument()
    await user.type(dialog.getByLabelText("Title (optional)"), "My receipt")
    await user.click(dialog.getByRole("button", { name: "Link a document" }))
    expect(await screen.findByRole("link", { name: /My receipt/ })).toHaveAttribute("href", address)
  })

  it("reuses another item's link and leaves its link when this one is removed", async () => {
    const other = { ...invoice, attributes: { ...invoice.attributes, commodity_ids: ["lamp"] } }
    server.use(...documentReferenceScenario(slug, [other], linkedItems))
    const user = userEvent.setup()
    const { unmount } = renderList()
    await user.click(screen.getByRole("button", { name: "Link a document" }))
    const add = within(screen.getByRole("dialog"))
    await user.type(add.getByLabelText("Document address"), address)
    expect(await add.findByText(/already linked to 1 item/)).toBeInTheDocument()
    await user.click(add.getByRole("button", { name: "Link a document" }))
    expect(await screen.findByRole("link", { name: "Desk lamp" })).toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: "Actions for Hardware invoice" }))
    await user.click(screen.getByRole("menuitem", { name: "Remove link" }))
    const remove = within(screen.getByRole("dialog"))
    expect(remove.getByText(/Other items keep their links/)).toBeInTheDocument()
    await user.click(remove.getByRole("button", { name: "Remove link" }))
    await waitFor(() => expect(screen.queryByTestId("linked-document-row")).not.toBeInTheDocument())
    unmount()
    renderWithProviders({ children: <LinkedDocuments slug={slug} commodityId="lamp" canEdit /> })
    expect(await screen.findByRole("link", { name: /Hardware invoice/ })).toBeInTheDocument()
  })

  it("renames a reference and explains what removing its last link does", async () => {
    const only = { ...invoice, attributes: { ...invoice.attributes, commodity_ids: [itemId] } }
    server.use(...documentReferenceScenario(slug, [only], linkedItems))
    const user = userEvent.setup()
    renderList()
    await user.click(await screen.findByRole("button", { name: "Actions for Hardware invoice" }))
    await user.click(screen.getByRole("menuitem", { name: "Rename" }))
    const form = within(screen.getByRole("dialog"))
    await user.clear(form.getByLabelText("Title"))
    await user.type(form.getByLabelText("Title"), "Renamed invoice")
    await user.click(form.getByRole("button", { name: "Save" }))
    await user.click(await screen.findByRole("button", { name: "Actions for Renamed invoice" }))
    await user.click(screen.getByRole("menuitem", { name: "Remove link" }))
    expect(screen.getByText(/last link in the group/)).toBeInTheDocument()
  })

  it("warns before saving a public Paperless share address", async () => {
    server.use(...documentReferenceScenario(slug))
    const user = userEvent.setup()
    renderList()
    await user.click(screen.getByRole("button", { name: "Link a document" }))
    const dialog = within(screen.getByRole("dialog"))
    await user.type(dialog.getByLabelText("Document address"), "https://paperless.example/share/a")
    expect(dialog.getByText(/Anyone with this Paperless share address/)).toBeInTheDocument()
  })
})
