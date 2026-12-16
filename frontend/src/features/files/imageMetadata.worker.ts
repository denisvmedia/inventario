import { inspectImageResponse } from "./imageMetadata"

// The worker lives for one explicit request. Closing the dialog or hitting
// the time limit terminates it, including a stalled fetch or parser.
self.onmessage = async ({ data }: MessageEvent<string>) => {
  try {
    const response = await fetch(data, { mode: "same-origin", redirect: "error" })
    self.postMessage(await inspectImageResponse(response))
  } catch {
    self.postMessage("unreadable")
  }
}
