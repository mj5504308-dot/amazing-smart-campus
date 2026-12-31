# AI Tutor secure activation checklist

This folder contains a prepared Supabase Edge Function. It is **not deployed or active**.

## Required adult-school approval before activation
1. An authorised adult administrator reviews OpenAI's current API terms and under-18 guidance, applicable Nigerian child-data/privacy requirements, and obtains any required parent/guardian consent.
2. The school approves the provider, the exact student groups, a written safeguarding/reporting process, and a spending limit. The 10-question daily limit in the function is a usage cap, not a guarantee of free service or a complete billing cap.
3. An administrator applies `supabase/migrations/202612310001_ai_tutor_usage.sql`.
4. Deploy this function with JWT verification enabled (the default for Supabase functions).
5. Configure server-side secrets only: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `OPENAI_API_KEY`, `OPENAI_MODEL`, and `AI_TUTOR_ALLOWED_ORIGIN`. Never put service-role or provider keys in HTML, JavaScript shipped to browsers, GitHub Pages, or chat.
6. Set an organisation/project API budget and usage alerts in the provider dashboard. Test with administrator-owned test accounts and no real student personal data.
7. Only then enable the browser form to call the function. Keep the tutor text-only; questions are not written to the database by this function. The database stores daily request counts only.

## Endpoint contract
POST `/functions/v1/ai-tutor` with the signed-in student's bearer token and JSON:
`{"question":"...","className":"JSS 1","subject":"Mathematics"}`

The function checks the authenticated active Student profile, enforces 10 requests per UTC day atomically, limits question length, moderates both the question and answer, does not persist question text in the school database, and returns a short age-appropriate answer. Provider and server errors are intentionally not exposed to the student.

## Important provider-retention limitation
The Responses API request sets `store: false`, so this function does not request application-state storage for the response. This does **not** disable OpenAI abuse-monitoring logs: current OpenAI documentation says these may include prompts and responses and are generally retained for up to 30 days. For users under 13 or below the applicable age of digital consent, OpenAI's under-18 guidance requires Zero Data Retention before processing their personal data. The school must review the current rules and determine whether this service is suitable for Primary pupils; do not enable AI access for younger pupils until the required retention controls and consent/legal review are complete. Never describe this setup as zero-retention unless the organisation has actually been approved for and configured that control.

**Important:** this scaffold is not a substitute for school review, parental consent where required, provider approval, moderation operations, or legal advice. Do not deploy or activate it until those steps are completed.
