-- Amazing International School: secure results foundation
-- Apply only to a NEW Supabase project after an authorised adult school administrator
-- has reviewed the schema. This migration creates structure; it does not create accounts
-- or import real student records.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  role text not null check (role in ('student','parent','teacher','admin')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.school_classes (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  is_active boolean not null default true
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  is_active boolean not null default true
);

create table if not exists public.academic_terms (
  id uuid primary key default gen_random_uuid(),
  name text not null check (name in ('First Term','Second Term','Third Term')),
  academic_year text not null,
  starts_on date,
  ends_on date,
  is_active boolean not null default false,
  unique(name, academic_year)
);

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  admission_number text not null unique,
  full_name text not null,
  class_id uuid not null references public.school_classes(id),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.student_accounts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  student_id uuid not null unique references public.students(id) on delete cascade
);

create table if not exists public.parent_student_links (
  parent_user_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  relationship text,
  verified_at timestamptz,
  primary key(parent_user_id, student_id)
);

create table if not exists public.teacher_subject_assignments (
  id uuid primary key default gen_random_uuid(),
  teacher_user_id uuid not null references public.profiles(id),
  class_id uuid not null references public.school_classes(id),
  subject_id uuid not null references public.subjects(id),
  term_id uuid not null references public.academic_terms(id),
  unique(teacher_user_id, class_id, subject_id, term_id)
);

create table if not exists public.student_results (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id),
  term_id uuid not null references public.academic_terms(id),
  subject_id uuid not null references public.subjects(id),
  ca_score numeric(5,2) not null check (ca_score between 0 and 40),
  exam_score numeric(5,2) not null check (exam_score between 0 and 60),
  total_score numeric(5,2) generated always as (ca_score + exam_score) stored,
  teacher_comment text,
  teacher_user_id uuid not null references public.profiles(id),
  status text not null default 'draft' check (status in ('draft','submitted','approved','published','returned')),
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(student_id, term_id, subject_id)
);

create table if not exists public.result_access_codes (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references public.student_results(id) on delete cascade,
  code_hash bytea not null unique,
  code_prefix text not null,
  generated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  last_used_at timestamptz,
  use_count integer not null default 0
);

create table if not exists public.result_code_attempts (
  user_id uuid not null references public.profiles(id) on delete cascade,
  window_started_at timestamptz not null default now(),
  attempts integer not null default 0,
  primary key(user_id)
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
