import { useEffect, useState } from "react"

const DAY = 86_400_000

function utcMidnight() {
  return Math.floor(Date.now() / DAY) * DAY
}

// Warranty and due-date filters advance at midnight UTC. Also check on
// resume, since a suspended tab may have missed its timer.
export function useUtcDay() {
  const [day, setDay] = useState(utcMidnight)
  useEffect(() => {
    const update = () => setDay(utcMidnight())
    const timer = window.setTimeout(update, Math.max(0, day + DAY - Date.now()))
    document.addEventListener("visibilitychange", update)
    window.addEventListener("focus", update)
    return () => {
      window.clearTimeout(timer)
      document.removeEventListener("visibilitychange", update)
      window.removeEventListener("focus", update)
    }
  }, [day])
  return day
}
