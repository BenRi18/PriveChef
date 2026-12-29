// Records every database call the code makes; tables answer from `state`.
export const calls: { kind: string; table?: string; fn?: string; args?: any; ops?: any[] }[] = [];
export const state: { tables: Record<string, any[]>; rpcError: Record<string, { code: string; message: string }> } = { tables: {}, rpcError: {} };

function builder(table: string) {
  const ops: any[] = [];
  let single = false;
  const self: any = {
    then(res: any, rej: any) {
      calls.push({ kind: "from", table, ops });
      const update = ops.find((o) => o[0] === "update" || o[0] === "upsert" || o[0] === "insert");
      if (update) {
        if (table === "stripe_events" && update[0] === "upsert") (state.tables.stripe_events ||= []).push(update[1]);
        return Promise.resolve({ data: null, error: null }).then(res, rej);
      }
      let rows = [...(state.tables[table] ?? [])];
      for (const o of ops) if (o[0] === "eq") rows = rows.filter((r) => r[o[1]] === o[2]);
      const data = single ? rows[0] ?? null : rows;
      return Promise.resolve({ data, error: null }).then(res, rej);
    },
  };
  for (const m of ["select", "eq", "neq", "or", "order", "limit", "in", "is", "update", "upsert", "insert"]) {
    self[m] = (...a: any[]) => { ops.push([m, ...a]); return self; };
  }
  self.single = () => { single = true; return self; };
  self.maybeSingle = () => { single = true; return self; };
  return self;
}

export function createAdminClient() {
  return {
    from: (t: string) => builder(t),
    rpc: async (fn: string, args: any) => {
      calls.push({ kind: "rpc", fn, args });
      const e = state.rpcError[fn];
      return e ? { data: null, error: e } : { data: fn === "booking_collected" ? 0 : null, error: null };
    },
  };
}
