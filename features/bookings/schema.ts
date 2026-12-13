import { z } from "zod";

export const bookingRequestSchema = z.object({
  freelancer_id: z.uuid(),
  service_id: z.uuid().optional().or(z.literal("").transform(() => undefined)),
  event_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Choose a date"),
  start_time: z.string().regex(/^\d{2}:\d{2}$/, "Choose a time").optional().or(z.literal("").transform(() => undefined)),
  quantity: z.coerce.number().int().min(1, "At least 1").max(500),
  country_code: z.string().trim().toUpperCase().regex(/^[A-Z]{2}$/, "Choose a country"),
  city: z.string().trim().min(1, "Enter the city or town").max(80),
  address: z.string().trim().max(200).optional().default(""),
  requirements: z.string().trim().max(1000).optional().default(""),
  notes: z.string().trim().max(1500).optional().default(""),
});

export const REASONS = {
  no_show: "They didn't turn up",
  quality: "It wasn't what was agreed",
  safety: "Safety or behaviour",
  other: "Something else",
} as const;
