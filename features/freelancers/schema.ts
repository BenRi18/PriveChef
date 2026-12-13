import { z } from "zod";

export const profileSchema = z.object({
  headline: z.string().trim().min(4, "Describe what you do in a few words").max(80),
  bio: z.string().trim().min(40, "Write at least a couple of sentences (40+ characters)").max(2000),
  languages: z.string().trim().max(200).default(""),
  years_experience: z.coerce.number().int().min(0).max(80).optional().or(z.literal("").transform(() => undefined)),
});

export const locationSchema = z.object({
  base_country: z.string().trim().toUpperCase().regex(/^[A-Z]{2}$/, "Choose your country"),
  base_city: z.string().trim().min(1, "Enter your city or region").max(80),
  travel_scope: z.enum(["local", "national", "international"]),
  whatsapp: z.string().trim().max(30).optional().default(""),
});

export function parseLanguages(raw: string) {
  return raw.split(",").map((s) => s.trim()).filter(Boolean).slice(0, 10);
}
