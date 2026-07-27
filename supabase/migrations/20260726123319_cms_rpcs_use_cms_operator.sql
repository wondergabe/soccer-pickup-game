CREATE OR REPLACE FUNCTION public.delete_cms_page(p_slug text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can manage pages.';
  end if;
  delete from public.cms_pages where slug = p_slug;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_seo_faq(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  delete from public.seo_faqs where id = p_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_seo_page_meta(p_path text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  delete from public.seo_page_meta where path = p_path;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_seo_pillar(p_slug text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  -- Spokes cascade with the pillar (on delete cascade).
  delete from public.seo_resource_pillars where slug = p_slug;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_seo_spoke(p_pillar_slug text, p_slug text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  delete from public.seo_resource_spokes
   where pillar_slug = p_pillar_slug and slug = p_slug;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.get_cms_page(p_slug text)
 RETURNS TABLE(slug text, title text, meta_description text, og_image_url text, body_html text, body_json jsonb, status text, page_type text, author_name text, canonical_url text, noindex boolean, is_template boolean, template_label text, published_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.slug, p.title, p.meta_description, p.og_image_url,
         p.body_html, p.body_json, p.status, p.page_type,
         p.author_name, p.canonical_url, p.noindex, p.is_template,
         p.template_label, p.published_at, p.updated_at
  from public.cms_pages p
  where p.slug = p_slug
    and (p.status = 'published' or public.is_cms_operator());
$function$
;

CREATE OR REPLACE FUNCTION public.list_all_cms_pages()
 RETURNS TABLE(slug text, title text, status text, page_type text, noindex boolean, is_template boolean, template_label text, published_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can manage pages.';
  end if;
  return query
  select p.slug, p.title, p.status, p.page_type, p.noindex,
         p.is_template, p.template_label, p.published_at, p.updated_at
  from public.cms_pages p
  order by p.updated_at desc;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.set_cms_page_status(p_slug text, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can manage pages.';
  end if;
  if p_status not in ('draft', 'published') then
    raise exception 'Status must be draft or published.';
  end if;
  update public.cms_pages set
    status = p_status,
    published_at = case
      when p_status = 'published' and published_at is null then now()
      when p_status = 'published' then published_at
      else null
    end,
    updated_at = now()
  where slug = p_slug;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.upsert_cms_page(p_slug text, p_title text, p_meta_description text, p_og_image_url text, p_body_html text, p_body_json jsonb, p_status text, p_page_type text DEFAULT 'page'::text, p_author_name text DEFAULT NULL::text, p_canonical_url text DEFAULT NULL::text, p_noindex boolean DEFAULT false, p_is_template boolean DEFAULT false, p_template_label text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can manage pages.';
  end if;
  if p_slug is null or p_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'Slug must be lowercase-kebab-case, e.g. "how-it-works".';
  end if;
  if btrim(coalesce(p_title, '')) = '' then
    raise exception 'Title is required.';
  end if;
  if char_length(coalesce(p_meta_description, '')) > 160 then
    raise exception 'Meta description must be 160 characters or fewer.';
  end if;
  if p_status not in ('draft', 'published') then
    raise exception 'Status must be draft or published.';
  end if;
  -- Blocks are an ordered array; anything else is a caller bug, not content.
  if p_body_json is not null and jsonb_typeof(p_body_json) <> 'array' then
    raise exception 'Page body must be an array of blocks.';
  end if;
  if coalesce(p_page_type, 'page') not in ('page', 'article') then
    raise exception 'Page type must be page or article.';
  end if;

  insert into public.cms_pages
    (slug, title, meta_description, og_image_url, body_html, body_json, status,
     page_type, author_name, canonical_url, noindex, is_template, template_label,
     published_at, updated_at)
  values (
    p_slug, btrim(p_title), nullif(btrim(coalesce(p_meta_description, '')), ''),
    nullif(btrim(coalesce(p_og_image_url, '')), ''), coalesce(p_body_html, ''),
    coalesce(p_body_json, '[]'::jsonb), p_status,
    coalesce(p_page_type, 'page'),
    nullif(btrim(coalesce(p_author_name, '')), ''),
    nullif(btrim(coalesce(p_canonical_url, '')), ''),
    coalesce(p_noindex, false),
    coalesce(p_is_template, false),
    nullif(btrim(coalesce(p_template_label, '')), ''),
    case when p_status = 'published' then now() else null end,
    now()
  )
  on conflict (slug) do update set
    title = excluded.title,
    meta_description = excluded.meta_description,
    og_image_url = excluded.og_image_url,
    body_html = excluded.body_html,
    body_json = excluded.body_json,
    status = excluded.status,
    page_type = excluded.page_type,
    author_name = excluded.author_name,
    canonical_url = excluded.canonical_url,
    noindex = excluded.noindex,
    is_template = excluded.is_template,
    template_label = excluded.template_label,
    -- Stamp published_at the first time it goes live; keep the original after.
    published_at = case
      when excluded.status = 'published' and public.cms_pages.published_at is null then now()
      when excluded.status = 'published' then public.cms_pages.published_at
      else null
    end,
    updated_at = now();
end;
$function$
;

CREATE OR REPLACE FUNCTION public.upsert_seo_faq(p_group text, p_question text, p_answer text, p_sort_order integer DEFAULT 0, p_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  if p_group not in ('home', 'facilities') then
    raise exception 'Unknown FAQ group "%".', p_group;
  end if;
  if btrim(coalesce(p_question, '')) = '' then
    raise exception 'Question is required.';
  end if;
  if btrim(coalesce(p_answer, '')) = '' then
    raise exception 'Answer is required.';
  end if;

  if p_id is not null and exists (select 1 from public.seo_faqs where id = p_id) then
    update public.seo_faqs
       set page_group = p_group,
           question = btrim(p_question),
           answer = btrim(p_answer),
           sort_order = p_sort_order,
           updated_at = now()
     where id = p_id;
    v_id := p_id;
  else
    insert into public.seo_faqs (page_group, question, answer, sort_order, updated_at)
    values (p_group, btrim(p_question), btrim(p_answer), p_sort_order, now())
    returning id into v_id;
  end if;

  return v_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.upsert_seo_page_meta(p_path text, p_title text, p_description text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  if p_path is null or btrim(p_path) = '' or left(btrim(p_path), 1) <> '/' then
    raise exception 'Path must be a leading-slash path, e.g. "/facilities".';
  end if;

  insert into public.seo_page_meta (path, title, description, updated_at)
  values (
    btrim(p_path),
    nullif(btrim(coalesce(p_title, '')), ''),
    nullif(btrim(coalesce(p_description, '')), ''),
    now()
  )
  on conflict (path) do update
    set title = excluded.title,
        description = excluded.description,
        updated_at = now();
end;
$function$
;

CREATE OR REPLACE FUNCTION public.upsert_seo_pillar(p_slug text, p_title text, p_meta_description text, p_quick_answer text, p_anchor text, p_intro text[], p_sections jsonb, p_sort_order integer DEFAULT 0)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  if p_slug is null or p_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'Slug must be lowercase-kebab-case, e.g. "pickup-soccer".';
  end if;
  if btrim(coalesce(p_title, '')) = '' then
    raise exception 'Title is required.';
  end if;
  if char_length(coalesce(p_meta_description, '')) = 0
     or char_length(p_meta_description) > 160 then
    raise exception 'Meta description must be 1–160 characters.';
  end if;
  if btrim(coalesce(p_quick_answer, '')) = '' then
    raise exception 'Quick answer is required.';
  end if;

  insert into public.seo_resource_pillars
    (slug, title, meta_description, quick_answer, anchor, intro, sections, sort_order, updated_at)
  values
    (p_slug, btrim(p_title), p_meta_description, btrim(p_quick_answer),
     coalesce(nullif(btrim(p_anchor), ''), btrim(p_title)),
     coalesce(p_intro, '{}'), coalesce(p_sections, '[]'), p_sort_order, now())
  on conflict (slug) do update
    set title = excluded.title,
        meta_description = excluded.meta_description,
        quick_answer = excluded.quick_answer,
        anchor = excluded.anchor,
        intro = excluded.intro,
        sections = excluded.sections,
        sort_order = excluded.sort_order,
        updated_at = now();
end;
$function$
;

CREATE OR REPLACE FUNCTION public.upsert_seo_spoke(p_pillar_slug text, p_slug text, p_title text, p_meta_description text, p_quick_answer text, p_anchor text, p_sections jsonb, p_date_published date DEFAULT CURRENT_DATE, p_sort_order integer DEFAULT 0)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_cms_operator() then
    raise exception 'Not authorized: only the operator can edit SEO content.';
  end if;
  if not exists (select 1 from public.seo_resource_pillars where slug = p_pillar_slug) then
    raise exception 'Pillar "%" does not exist — create it first.', p_pillar_slug;
  end if;
  if p_slug is null or p_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'Slug must be lowercase-kebab-case, e.g. "what-to-bring".';
  end if;
  if btrim(coalesce(p_title, '')) = '' then
    raise exception 'Title is required.';
  end if;
  if char_length(coalesce(p_meta_description, '')) = 0
     or char_length(p_meta_description) > 160 then
    raise exception 'Meta description must be 1–160 characters.';
  end if;
  if btrim(coalesce(p_quick_answer, '')) = '' then
    raise exception 'Quick answer is required.';
  end if;

  insert into public.seo_resource_spokes
    (pillar_slug, slug, title, meta_description, quick_answer, anchor,
     date_published, sections, sort_order, updated_at)
  values
    (p_pillar_slug, p_slug, btrim(p_title), p_meta_description, btrim(p_quick_answer),
     coalesce(nullif(btrim(p_anchor), ''), btrim(p_title)),
     coalesce(p_date_published, current_date), coalesce(p_sections, '[]'), p_sort_order, now())
  on conflict (pillar_slug, slug) do update
    set title = excluded.title,
        meta_description = excluded.meta_description,
        quick_answer = excluded.quick_answer,
        anchor = excluded.anchor,
        sections = excluded.sections,
        sort_order = excluded.sort_order,
        updated_at = now();
end;
$function$
;

-- Storage: the cms-media bucket follows the CMS role too.
drop policy if exists "cms-media operator insert" on storage.objects;
create policy "cms-media operator insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'cms-media' and public.is_cms_operator());

drop policy if exists "cms-media operator update" on storage.objects;
create policy "cms-media operator update" on storage.objects
  for update to authenticated
  using (bucket_id = 'cms-media' and public.is_cms_operator())
  with check (bucket_id = 'cms-media' and public.is_cms_operator());

drop policy if exists "cms-media operator delete" on storage.objects;
create policy "cms-media operator delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'cms-media' and public.is_cms_operator());;
