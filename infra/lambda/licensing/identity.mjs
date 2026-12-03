import { createHash } from "node:crypto";

export const hash = (value) => createHash("sha256").update(value).digest("hex");

export function normalizeEmail(value) {
  if (typeof value !== "string") throw new TypeError("Invalid email");
  const email = value.trim().toLowerCase();
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new TypeError("Invalid email");
  return email;
}
