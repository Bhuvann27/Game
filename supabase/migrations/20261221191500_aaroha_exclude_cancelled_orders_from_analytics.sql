do $block$
declare
  definition text;
  updated text;
  target text := E'from public.aaroha_orders\n    where created_at >= p_since and created_at < p_until\n  ),';
  replacement text := E'from public.aaroha_orders\n    where created_at >= p_since and created_at < p_until\n      and order_state <> ''cancelled''\n  ),';
begin
  definition := pg_get_functiondef('public.get_aaroha_analytics(timestamptz,timestamptz)'::regprocedure);
  if position(target in definition) = 0 then raise exception 'Could not locate analytics order filter; no change made.'; end if;
  updated := replace(definition,target,replacement);
  if updated = definition then raise exception 'Analytics function was not changed.'; end if;
  execute updated;
end;
$block$;
