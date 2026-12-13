const MAP: Record<string, [string, string]> = {
  requested: ["badge-warn", "Waiting for reply"],
  accepted: ["badge-gold", "Awaiting payment"],
  confirmed: ["badge-ok", "Confirmed"],
  completed: ["badge-ocean", "Completed"],
  declined: ["", "Declined"],
  cancelled: ["", "Cancelled"],
  expired: ["", "Expired"],
  pending: ["badge-warn", "Pending review"],
  approved: ["badge-ok", "Approved"],
  rejected: ["badge-danger", "Not accepted"],
  suspended: ["badge-danger", "Suspended"],
  missing: ["", "Not uploaded"],
  succeeded: ["badge-ok", "Paid"],
  failed: ["badge-danger", "Failed"],
  queued: ["badge-warn", "On its way"],
  processing: ["badge-gold", "Processing"],
  done: ["badge-ok", "Sent"],
};

export function StatusBadge({ status, label }: { status: string; label?: string }) {
  const [cls, text] = MAP[status] ?? ["", status];
  return <span className={`badge ${cls}`}>{label ?? text}</span>;
}
