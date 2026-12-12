### Security

- The image is built with Go 1.27.5, and `golang.org/x/net` (0.64.0) and
  `golang.org/x/crypto` (0.60.0) are updated. The Go 1.27.4 standard library
  and `golang.org/x/net` 0.63.0 had flaws in `net/http` and its HTTP/2 code,
  `mime/multipart` and `encoding/json` (GO-2026-7037, GO-2026-7038,
  GO-2026-7039, GO-2026-7049, GO-2026-7051, GO-2026-7052).
