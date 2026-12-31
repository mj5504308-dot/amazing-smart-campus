# Learning Content integration — administrator setup

This feature connects the Teacher Learning Content Studio, administrator review queue and student Learning Hub to Supabase.

## Apply in this order
1. Confirm the original school tables and security setup (01 and 02) have already been applied.
2. Run `supabase/setup/06-learning-content-catalog.sql` in Supabase SQL Editor. It safely adds Primary 1–6, JSS 1–3, SSS 1–3 and the Learning Hub subject catalogue.
3. Create the correct academic term for the school's current session in the Academic Terms table and mark only the current term active. Do not guess dates or term.
4. Assign the authorised Teacher account to each class, subject and term it is permitted to teach in Teacher Subject Assignments.
5. Run `supabase/migrations/202612310002_learning_content_and_practice.sql` in Supabase SQL Editor.
6. Confirm the authenticated Data API is enabled for the new tables and functions. The migration grants authenticated access and relies on RLS; do not enable anonymous access.
7. Sign in with the authorised Teacher account, submit a small test note and MCQ, then sign in as Administrator to approve and publish them.
8. Link a test Student account to its correct school class in Student Accounts. Only then can that student see published resources and submit practice tests.

## How it works
- Teacher submissions are saved centrally as `submitted`, not immediately published.
- Teachers can read their own submissions.
- Administrators approve submissions, then publish approved content in a separate action.
- Students and verified linked parents can read published content for their linked class only.
- MCQ answer keys are stored in a separate protected table. Students cannot read answer keys before a test.
- Practice tests are marked by the database RPC. Scores and selected option indexes are stored in the practice history.
- Audit log entries are created for submissions, review actions and practice attempts.

## Important
- The existing shared teacher account must have explicit class/subject/term assignments before it can submit.
- A student account must have a verified Student Accounts class link before class-specific content and server-side marking work.
- Do not add real student personal information to lesson notes or questions.
- Review the RLS policies and test using separate teacher, administrator and student accounts before real school use.
- The new migration is a database script; committing it to GitHub does not run it in Supabase.
