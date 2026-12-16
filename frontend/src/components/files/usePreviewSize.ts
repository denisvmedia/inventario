import { useLayoutEffect, useState } from "react"

// Measure the flex child left after the toolbar (and any thumbnail strip)
// has taken its space. Reattach when loading replaces the placeholder.
export function usePreviewSize() {
  const [node, ref] = useState<HTMLDivElement | null>(null)
  const [size, setSize] = useState({ width: 0, height: 0 })
  useLayoutEffect(() => {
    if (!node) return
    const measure = () => setSize({ width: node.clientWidth, height: node.clientHeight })
    measure()
    if (typeof ResizeObserver === "undefined") return
    const observer = new ResizeObserver(measure)
    observer.observe(node)
    return () => observer.disconnect()
  }, [node])
  return { ref, node, ...size }
}
