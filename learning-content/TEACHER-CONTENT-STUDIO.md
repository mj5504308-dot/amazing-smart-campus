# Teacher Content Studio — setup and operating notes

The Learning Content Studio in the Teacher portal currently supports:
- Adding lesson notes by Primary 1–6, JSS 1–3 and SSS 1–3.
- Categorising notes and MCQs by subject, topic and term.
- Four-option multiple-choice questions with a selected answer and optional explanation.
- Reviewing and deleting saved entries in the local preview.

## Important limitation
This first version saves data in the current browser's local storage only. It does not publish content to student accounts, synchronize across teacher devices, or provide a protected central school repository. Do not enter student personal information or sensitive records.

## Before school-wide publishing
The adult school administrator must approve and configure:
1. A protected Supabase content table and storage bucket.
2. Row-level security so only authorised teachers can create/edit content and students can read only approved content for their class.
3. An administrator review/publish workflow.
4. Backups, audit history and a tested restore process.
5. File type and size limits before enabling lesson-note attachments.

## Teacher content checklist
- Verify class, subject, topic and academic term.
- Check lesson notes for accuracy and age suitability.
- Check every MCQ option and answer key.
- Have the subject teacher or head of department review the set.
- Publish only after administrator approval.
