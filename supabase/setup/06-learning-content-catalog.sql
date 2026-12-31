-- Amazing International School: Primary and Secondary learning catalog.
-- Safe to run more than once. Does not create student accounts or academic records.
insert into public.school_classes(name,is_active) values
('Primary 1',true),('Primary 2',true),('Primary 3',true),('Primary 4',true),('Primary 5',true),('Primary 6',true),
('JSS 1',true),('JSS 2',true),('JSS 3',true),('SSS 1',true),('SSS 2',true),('SSS 3',true)
on conflict(name) do update set is_active=excluded.is_active;

insert into public.subjects(name,is_active) values
('Mathematics',true),('English Language',true),('Basic Science',true),('Basic Technology',true),
('Social Studies',true),('Computer Studies',true),('Civic Education',true),('Business Studies',true),
('Basic Agriculture',true),('Biology',true),('Chemistry',true),('Physics',true),
('Further Mathematics',true),('Geography',true),('Economics',true),('Government',true),
('Literature-in-English',true),('Commerce',true),('Accounting',true)
on conflict(name) do update set is_active=excluded.is_active;

-- The school administrator must create the correct academic term and mark only
-- the current term active in the Academic Terms table. Do not guess term dates here.
