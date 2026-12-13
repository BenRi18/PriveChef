import { z } from "zod";

const name = z.string().trim().min(1, "Required").max(60);
export const signInSchema = z.object({
  email: z.email("Enter a valid email").trim().toLowerCase(),
  password: z.string().min(1, "Enter your password"),
});

export const signUpSchema = z.object({
  first_name: name,
  last_name: name,
  email: z.email("Enter a valid email").trim().toLowerCase(),
  password: z.string().min(8, "Use at least 8 characters"),
  country_code: z.string().trim().toUpperCase().regex(/^[A-Z]{2}$/, "Choose your country"),
  city: z.string().trim().min(1, "Enter your city or region").max(80),
  terms: z.literal("on", { error: "Please accept the terms to continue" }),
});

export const emailSchema = z.object({ email: z.email("Enter a valid email").trim().toLowerCase() });
export const newPasswordSchema = z
  .object({ password: z.string().min(8, "Use at least 8 characters"), confirm: z.string() })
  .refine((d) => d.password === d.confirm, { message: "Passwords don't match", path: ["confirm"] });

/** Turn zod issues into { field: message } for inline errors. */
export function fieldErrors(error: z.ZodError) {
  const out: Record<string, string> = {};
  for (const issue of error.issues) {
    const key = String(issue.path[0] ?? "form");
    if (!out[key]) out[key] = issue.message;
  }
  return out;
}

/** Only allow same-site relative redirects. */
export function safeNext(next: FormDataEntryValue | string | null | undefined, fallback: string) {
  const s = typeof next === "string" ? next : "";
  return s.startsWith("/") && !s.startsWith("//") ? s : fallback;
}
