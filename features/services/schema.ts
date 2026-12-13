import { z } from "zod";
import { toCents } from "@/lib/format";

const price = z.string().trim().transform(toCents).refine((n) => Number.isFinite(n) && n >= 100, "Enter a price of at least 1.00");

export const serviceSchema = z.object({
  title: z.string().trim().min(2, "Give it a name customers will recognise").max(120),
  description: z.string().trim().max(1500).default(""),
  price,
  price_unit: z.string().trim().min(2).max(30),
  min_quantity: z.coerce.number().int().min(1, "At least 1").max(500),
});
