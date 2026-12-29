-- =====================================================================
-- 0014  Rebrand: Privé → Get Your Top
-- Renames the three sites, sets the chef site's domain and new taglines.
-- The entertainer and photographer domains stay empty until bought:
-- set them in the admin page (Sites and fees) when they're live.
-- =====================================================================

update public.verticals set site_name = 'Get Your Top Chef',
       domain = coalesce(domain, 'getyourtopchef.com'),
       tagline = 'Top private chefs, wherever you''re staying'
 where slug = 'chefs';
update public.verticals set site_name = 'Get Your Top Entertainer',
       tagline = 'Top entertainers for parties, weddings and villas'
 where slug = 'entertainers';
update public.verticals set site_name = 'Get Your Top Photographer',
       tagline = 'Top photographers for holidays, weddings and families'
 where slug = 'photographers';
