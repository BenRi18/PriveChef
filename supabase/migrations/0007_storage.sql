-- 0007 · Storage buckets
--   avatars       public profile photos, at <user id>/<file>
--   verification  private ID and certificates, at <user id>/<file>; readable
--                 only by the owner and admins (the app uses signed URLs)

insert into storage.buckets (id, name, public) values
  ('avatars', 'avatars', true),
  ('verification', 'verification', false)
on conflict (id) do nothing;

create policy avatars_public_read on storage.objects for select
  using (bucket_id = 'avatars');
create policy avatars_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_owner_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_owner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy verification_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text);
create policy verification_owner_or_admin_read on storage.objects for select to authenticated
  using (bucket_id = 'verification'
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
