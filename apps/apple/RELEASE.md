# Inventario for iPhone and iPad

Use your own Inventario server from an iPhone or iPad. Browse your things as rows or photo tiles. Open an item to see its photos, documents, location and history.

- Scan an item with the camera. If your server has a recognition provider, review the suggested details before saving.
- Find a place, lend an item, record repairs and maintenance, or print QR labels and an insurance report.
- Open Files to search your documents. In the Inbox you can finish a draft or review a scan.
- Switch inventories, manage members, make backups and restore items from Trash.
- Protect the app with a PIN and use Face ID or Touch ID on supported devices.

**Inventario Admin** is a separate app for server operators. Use it to manage tenants, users and inventories and see what a user sees while helping them. An inventory account alone cannot sign in to the back office.

## Requirements

Both apps need iOS or iPadOS 26 or later and an Inventario server running v0.10.0 or later. Changing a file's kind and finding files by item or place name require v0.11.0 or later. On v0.10.0 the server searches file titles and keeps the original kind when you edit a file.

## Installation

Install a signed build through TestFlight or the App Store when available. Inventario Admin goes to TestFlight first.

The files attached here are for developers. Each app has an unsigned Xcode archive for building and a Simulator app for testing on a Mac. Neither ZIP can be installed on a phone or tablet. Verify the four downloads together with `shasum -a 256 -c SHA256SUMS`.

- [Inventario guide and privacy](https://denisvmedia.github.io/inventario/edge/ios/#privacy)
- [Inventario Admin guide and privacy](https://denisvmedia.github.io/inventario/edge/ios-admin/#privacy)
