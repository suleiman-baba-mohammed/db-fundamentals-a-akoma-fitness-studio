# AI-Use Log

Tool used: Claude Code (Opus 5.5)

## How I used AI
- AI suggestions are hypotheses. I act on one only once I have evidence I can show: a
  query result, a probe or a test.
- Every modelling and design decision is mine. For each one I had the problem, the
  options and a recommendation laid out, and I approved, changed or rejected it before
  anything was written.
- Claude Code ran PostgreSQL, git and build commands in my local repository and pushed
  feature branches. It never merged anything: I opened and merged every pull request on
  GitHub myself.


## Log
| # | Date | What I asked, and why | What I checked, kept, changed or rejected |
|---|------|-----------------------|--------------------------------------------|
| 1 | 2026-12-09 | Where to run PostgreSQL. The recommendation was the PostgreSQL 18 already installed on Windows, to avoid installing anything | Rejected it and ran the lab README's `postgres:17` image in Docker inside WSL, so my database matches the version the lab names. Chose host port 5433 after the check showed the Windows service `postgresql-x64-18` already listens on 5432, where a client could connect to the wrong server without noticing. Confirmed the connection reports PostgreSQL 17.12. |
| 2 | 2026-12-09 | Whether member notes belong to the class. I first put a note column on the class | Changed to notes on the member. Akosua Mensah has the same knee-injury note on her HIIT, Pilates and Yoga rows (bookings 3, 8, 16), while the HIIT session on 2025-02-03 holds three different notes from three members, which one class column cannot store. Probe 3c later confirmed it: at most 1 distinct note per member, up to 6 per session. |
| 3 | 2026-12-09 | How to keep plan history. I proposed the current plan on the member plus a change log | Changed to a membership table with one row per period (`valid_from`). Tracing Yaa Boateng on 2025-02-01 through my design needed three steps (find the first change after the date, take its old plan, otherwise fall back to the current plan) and still could not say when a first plan started; the history table answers it with one lookup. Rejected keeping both, because the current plan would be stored twice and the copies could disagree. |
| 4 | 2026-12-09 | Where capacity lives. I proposed a capacity table keyed by class, and a table pairing class name with trainer | Dropped the capacity table: keyed by session it is one-to-one and only splits a row. Chose a class type holding the usual capacity, copied onto each session, so changing the usual capacity cannot rewrite how full past sessions were (question 1). Kept the trainer on the session even though each class name has one trainer in the export: a cover trainer could not be recorded, and question 2 would credit the wrong trainer. |
| 5 | 2026-12-09 | How to keep price history. I proposed adding a new plan row for each new price | Changed to a separate plan price table. With my design MONTHLY would have two plan ids, and a member's membership could not point at "MONTHLY" without picking one of them. |
| 6 | 2026-12-09 | What to store as the time a booking was made, when the export only has the class time | Chose `booked_at` filled automatically for new bookings and left unknown for the 95 imported ones. Rejected filling in the class time: for booking 40 (Kwame Owusu, Pilates 2025-02-14, after his plan change on 2025-02-10) it would state a booking time nobody knows, in the record used to settle disputes. Rejected filling in the import date: it falls after the class. |
| 7 | 2026-12-09 | Whether class packs should be counted down. Before deciding, I asked when Yaw Antwi started his pack | The data cannot say: he has no row in the change log, and his 11 bookings (2025-02-03 to 2025-02-27) all show CLASS_PACK on a 10-class pack. Decided not to count packs down, because no export records a pack purchase; enforcing it would mean inventing his purchases, which would then decide whether his 11th booking is accepted. |
| 8 | 2026-12-09 | Whether the capacity trigger I had approved (count the session's bookings after locking its row with `SELECT ... FOR UPDATE`) really stops two bookings for the last place. I had it tested with two connections booking a 1-place session at once, at each isolation level, instead of accepting the design on paper | The test disproved it: under REPEATABLE READ the second booking counted from its earlier snapshot and the session ended with 2 bookings. Chose to have the trigger write the session row (`UPDATE ... SET capacity = capacity`), after which all three isolation levels held at 1 booking and a control run without the write still overbooked. Rejected a stored booking count with a CHECK (it stores a value derived from other rows) and banning REPEATABLE READ (it forbids a legitimate isolation level). |
