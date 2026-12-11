# Evidence

Each file starts with the command it ran, the commit (and any uncommitted files, by
blob hash) it ran on, the date, the versions and the machine. A file records the code
as it was at that commit: a test count in an older file is that commit's count, not
today's. The latest full run, from an empty database to the demo, is
[app/08-data-access-cleanup.txt](app/08-data-access-cleanup.txt).

## Before any design

| File | What it shows |
|---|---|
| [before/01-load-raw.txt](before/01-load-raw.txt) | The three exports loaded exactly as given |
| [before/02-probes.txt](before/02-probes.txt) | The probes that measured the exports before the model was drawn |

## Schema and rules

| File | What it shows |
|---|---|
| [schema/01-tables.txt](schema/01-tables.txt) | The table tests: every single-row rule refuses what it should |
| [schema/02-capacity-rule.txt](schema/02-capacity-rule.txt) | The capacity rule's tests |
| [schema/02-capacity-race-before.txt](schema/02-capacity-race-before.txt) | Two connections racing for the last place against a rule that only counts: overbooked |
| [schema/02-capacity-race-after.txt](schema/02-capacity-race-after.txt) | The same race against the final rule: one booking at all three isolation levels |
| [schema/03-seed-load.txt](schema/03-seed-load.txt) | Loading the exports, with bookings 94 and 95 refused |
| [schema/03-seed-tests.txt](schema/03-seed-tests.txt) | The checks on the loaded data |
| [schema/04-history-rules.txt](schema/04-history-rules.txt) | The history rules' tests |
| [schema/05-member-leaving.txt](schema/05-member-leaving.txt) | The tests for a member who leaves |
| [schema/06-booking-timeline.txt](schema/06-booking-timeline.txt) | The dispute timeline's tests and Kwame Owusu's timeline |
| [schema/07-virtual-classes.txt](schema/07-virtual-classes.txt) | A virtual class added without changing the schema |
| [schema/08-session-and-plan-history.txt](schema/08-session-and-plan-history.txt) | Rewriting a past class, a plan or a cancellation time: accepted before, refused after |
| [schema/09-app-role.txt](schema/09-app-role.txt) | A superuser switching the capacity rule off, and `akoma_app` refused the same |

## Business questions

| File | What it shows |
|---|---|
| [queries/business-questions.txt](queries/business-questions.txt) | The five answers on the seed data |
| [queries/business-questions-empty-rows.txt](queries/business-questions-empty-rows.txt) | A class nobody booked and a member who never booked, included; members question 3 must leave out, left out |
| [queries/question-3-who-can-stop.txt](queries/question-3-who-can-stop.txt) | Question 3 before and after counting only members on a plan by that day |
| [queries/bind-parameters.txt](queries/bind-parameters.txt) | The same output with values sent by `\bind`, and values that try to change the query returning nothing |

## Java data-access layer and demo

| File | What it shows |
|---|---|
| [app/01-connections-and-transactions.txt](app/01-connections-and-transactions.txt) | Settings and transactions: commit, rollback and retry |
| [app/02-member-dao.txt](app/02-member-dao.txt) | The member DAO's tests |
| [app/03-booking-dao.txt](app/03-booking-dao.txt) | The booking DAO's tests |
| [app/04-demo.txt](app/04-demo.txt) | The demo run twice in a row, and the checks after it |
| [app/05-readme-from-nothing.txt](app/05-readme-from-nothing.txt) | The README followed from an empty machine |
| [app/06-refusal-messages-and-failures.txt](app/06-refusal-messages-and-failures.txt) | Refusal messages, the blank phone check and the demo stopping with exit code 1 |
| [app/07-from-nothing-after-review.txt](app/07-from-nothing-after-review.txt) | Everything from nothing after the first review's fixes |
| [app/08-data-access-cleanup.txt](app/08-data-access-cleanup.txt) | Everything from nothing after the data-access cleanup, with the studio's day checked against another time zone |
