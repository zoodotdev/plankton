export function decide(
  width: number,
  here: number,
  index: number,
  prior: number
): number | null {
  const next =
    3 * (31 - Math.clz32(width) + 1) <
    Math.max(0, here - index) + Math.max(0, index - here)
      ? prior +
        Math.max(
          0,
          Math.max(0, here - index) +
            Math.max(0, index - here) -
            3 * (31 - Math.clz32(width) + 1)
        )
      : 0
  return next < Math.max(0, 2 * width - 1) ? next : null
}
