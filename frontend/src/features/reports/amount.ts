// The classes of an amount in a report card whose box is a size container
// (`@container`). The amount keeps one line, since a total broken after
// "CZK 1,234,6" reads as a smaller number, and its size follows the card,
// up to text-2xl, so 9,999,999.99 with a three-letter currency code fits.
export const reportAmountClass =
  "whitespace-nowrap text-[length:min(1.5rem,10cqi)] font-bold leading-snug tabular-nums"
