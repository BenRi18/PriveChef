// The real lib/stripe, but the client talks to the fake Stripe server.
import Stripe from "stripe";
export * from "../../lib/stripe";
let c: Stripe | null = null;
export function stripe() {
  return (c ||= new Stripe("sk_test_fake", { host: "127.0.0.1", port: 12111, protocol: "http", maxNetworkRetries: 0 }));
}
