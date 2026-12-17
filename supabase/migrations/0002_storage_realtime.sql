-- Supabase-specific pieces (storage + realtime).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('avatars', 'avatars', true, 2097152, array['image/jpeg','image/png','image/webp']),
  ('receipts', 'receipts', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

-- avatars/{user_id}/...
create policy avatar_write on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy avatar_list on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatar_remove on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- receipts/{user_id}/{expense_id}.ext : owner writes, expense participants read
create policy receipt_write on storage.objects for insert to authenticated
  with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy receipt_read on storage.objects for select to authenticated using (
  bucket_id = 'receipts' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or exists (select 1 from public.expenses e where e.receipt_path = name and public.can_see_expense(e.id))));

alter publication supabase_realtime add table
  public.books, public.contacts, public.contact_invitations, public.expenses, public.expense_participants, public.settlements, public.notifications;
