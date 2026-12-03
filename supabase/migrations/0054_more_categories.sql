-- More categories, so people can post almost anything they want to sell.
-- The first four (Electronics, Fashion, Furniture, Household goods) stay as they are.
-- Staff can rename, hide (is_active = false) or reorder any of these later.
-- requires_review = true marks kinds of item where a person should always look first.

insert into public.categories (slug, name, sort_order, requires_review) values
  ('phones-tablets',      'Phones and tablets',            5,  false),
  ('computers',           'Computers and accessories',     6,  false),
  ('home-appliances',     'Home appliances',               7,  false),
  ('vehicles',            'Vehicles',                      8,  true),
  ('vehicle-parts',       'Vehicle parts and accessories', 9,  false),
  ('property',            'Property and land',             10, true),
  ('beauty',              'Beauty and personal care',      11, false),
  ('health',              'Health and wellness',           12, true),
  ('baby-kids',           'Baby and kids',                 13, false),
  ('groceries',           'Food and groceries',            14, false),
  ('farming',             'Farming and agriculture',       15, false),
  ('livestock-pets',      'Livestock and pets',            16, true),
  ('building-tools',      'Building materials and tools',  17, false),
  ('business-equipment',  'Business and office equipment', 18, false),
  ('sports-fitness',      'Sports and fitness',            19, false),
  ('books-school',        'Books, school and stationery',  20, false),
  ('music-instruments',   'Music and instruments',         21, false),
  ('games-consoles',      'Games and consoles',            22, false),
  ('jewellery-watches',   'Jewellery and watches',         23, false),
  ('art-crafts-decor',    'Art, crafts and decor',         24, false),
  ('events-party',        'Events and party supplies',     25, false),
  ('other',               'Other',                         99, false)
on conflict (slug) do nothing;
