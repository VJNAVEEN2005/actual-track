# AI Assistant v2 — Implementation Plan (mobile first)

Goal: fix existing bugs and AI slowness, then turn the AI Advisor into a real
assistant that can add/edit/analyse everything, read uploaded statements, and
never write to the ledger without the user's approval. **No existing data may be
lost** — no DB version bump that drops tables, only additive changes.

## 0. Ground rules for data safety
- DB stays at version 5. New storage (chat history, pending imports) goes in
  `app_settings` or new `CREATE TABLE IF NOT EXISTS` tables created in
  `_ensureTables` — never `DROP`, never `ALTER` existing columns.
- Every AI write goes through the existing `AppProvider` methods (same code
  paths the manual UI uses), so balances/envelopes stay consistent.
- Old Gemini key/model settings are migrated, not discarded.

## 1. Bugs found so far
| # | Bug | Fix |
|---|-----|-----|
| B1 | AI Advisor screen (index 6) is not reachable from any nav (mobile or desktop) | Add AI entry to mobile bottom bar + desktop sidebar |
| B2 | Settings has no field to enter the AI key (code exists but is unused) while the AI tells users to add the key in Settings | New "AI Assistant" section in Settings: provider, key, model |
| B3 | Chat history is wiped every time you switch tabs (state lives in the widget) | Keep chat in a provider + persist to local DB |
| B4 | Welcome message shows a hard-coded "₹24,850.00" balance | Use the real liquid balance |
| B5 | AI account/category matching uses loose `contains` ("Cash" matches "Cashback Card") and silently falls back to the first account | Exact → prefix → contains matching; unresolved names are shown to the user to pick, not guessed |
| B6 | AI-created envelopes/accounts all get the same colour/icon | Pick icon/colour from name |
| B7 | RenderFlex overflow errors logged on small screens (flutter_error.log) | Fix AI screen top bar overflow on phones (model dropdown + title in one row) |
| B8 | Analyzer warnings (unused fields/methods in settings, calendar) | Remove the dead code that this work replaces |

(Plus any bugs the user reports.)

## 2. AI slowness — causes and fixes
| Cause | Fix |
|-------|-----|
| Every tool call makes a **second** full network round-trip just to get a confirmation sentence | Drop the follow-up call; build the confirmation text locally |
| No streaming — user stares at a spinner until the full reply arrives | Stream responses (SSE) for all providers; text appears token by token |
| Whole chat (all Markdown + charts) rebuilds on every provider change (`context.watch` at top) | Narrow rebuilds; message widgets are cached |
| Full context dump (all accounts/envelopes) sent every turn, history includes raw OpenUI blocks | Compact context; strip OpenUI blocks from history; cap history |
| New HTTP connection per request | Reuse one `http.Client` (keep-alive) |
| Default model may be a slow/large one | Default to each provider's fast model; user can change |

## 3. Provider layer + "login" + model selection
**Important constraint:** Claude (claude.ai) and ChatGPT subscriptions cannot be
used by third-party apps via "Sign in with Claude/ChatGPT" — neither company
offers that to outside apps, and using consumer-plan logins in another app is
against their terms. The supported way is an **API key** from each provider.

- `AiProvider` interface with 3 implementations: **Claude (Anthropic)**,
  **OpenAI (ChatGPT models)**, **Gemini** (existing).
- "Connect" screen per provider: paste key → we validate it with a tiny request
  → shows Connected ✓ / error. Link button opens the provider's key page.
- Keys stored with `flutter_secure_storage` (Android Keystore), not plain SQLite.
- Model picker: per-provider list, fetched live from the provider's
  `/models` endpoint when possible, with a built-in fallback list.
- Same tool definitions translated to each provider's tool-calling format.

## 4. Chat can do everything (always confirm before writing)
Tools (read tools run immediately, write tools only produce a proposal card):
- Read: `get_summary`, `search_transactions`, `get_spending_analysis`,
  `list_accounts`, `list_envelopes`, `get_schedules`
- Write (proposal → Confirm/Edit/Cancel): add / edit / delete transaction,
  transfer, create / edit envelope, update budget, create account,
  update investment value, add schedule
- Proposal card lets the user edit fields (amount, account, category) before
  confirming. Nothing touches the DB until Confirm.

## 5. Statement upload (photo, PDF, Excel/CSV)
1. Attach button in chat → camera / gallery / file (PDF, XLSX, CSV, TXT).
2. Images & PDFs are sent to the model directly (all 3 providers accept them);
   Excel/CSV are converted to text on-device first.
3. AI returns structured rows: date, payee, amount, debit/credit, suggested
   category, suggested account (+ "new" flags).
4. App compares every row against existing transactions (same account, amount
   within ₹1, date ±3 days, similar payee) → marks **Duplicate / Possible
   duplicate / New**.
5. **Review screen** (nothing saved yet): table of rows with checkboxes,
   duplicates unticked by default, per-row category/account dropdowns, plus a
   list of new envelopes / accounts the AI wants to create (each can be
   approved, renamed, or mapped to an existing one).
6. User taps "Import N transactions" → summary dialog → confirm → saved in one
   batch. Then the AI posts a summary in chat.

## 6. Verification
- `flutter analyze` clean, unit tests for duplicate matching + name matching.
- Build debug APK, run on emulator/phone: existing DB from v1.3.0 opens with all
  data intact (install over the old version, not fresh).
- Manual test of each provider with a real key (needs user's keys).
