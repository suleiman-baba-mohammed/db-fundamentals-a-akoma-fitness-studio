Every step of README.md, "Running it", from a database that does not exist, run from the repository root.
Code: on top of commit 242c6f8, uncommitted: README.md blob bd8d9ebc8fbdb84993bc3db0a2622f8528f2fc6b, DESIGN.md blob 7a7411924d625057942f0534a048479ba95f8784, src/test/java/com/akoma/demo/DemoTest.java blob 422af3e590f0d23ebf44a8af90c7bf89e0e8b687, src/main/java/com/akoma/dao/JdbcBookingDao.java blob 1211b7482a414a6201dda6edc2b0e882b2d69d19, src/main/java/com/akoma/demo/Demo.java blob 77aa05698efd3e604548c18c8f446b2951e0d77e, src/test/java/com/akoma/dao/JdbcMemberDaoTest.java blob e59b72156c389fb72d78eda985fcf22c0819c760, src/test/java/com/akoma/dao/TestClasses.java blob ed8665e28d268b7f7152f712760fcaee0fbfadb3, src/test/java/com/akoma/db/DatabaseSettingsTest.java blob 8bf47c5b48cee6ca1f865c71d6719e67ab538459
Date: 2026-12-10 20:51:26 +0000
Server: PostgreSQL 17.12 (Debian 17.12-1.pgdg13+1) on x86_64-pc-linux-gnu, compiled by gcc (Debian 14.2.0-19) 14.2.0, 64-bit
Server host: Docker image postgres:17 (container akoma-db) on WSL 2, Ubuntu 26.04, host port 5433
Client: psql (PostgreSQL) 18.7, GNU bash 5.3.15(2)-release
Java: openjdk version "25.0.5.0.2" 2026-10-22 LTS
Maven: Apache Maven 3.9.16 (2bdd9fddda4b155ebf8000e807eb73fd829a51d5)
Machine: Windows 11 Pro 10.0.26300, 8 logical CPUs

$ psql ... -d postgres -c 'DROP DATABASE akoma'
DROP DATABASE
akoma databases: 0

$ psql -h localhost -p 5433 -U postgres -d postgres -f db/build.sql
exit 0; akoma databases: 1

$ for t in db/tests/0*_test.sql; do psql ... -d akoma -At -f "$t"; done
db/tests/01_tables_test.sql: exit 0, 37 PASS, 0 FAIL
db/tests/02_capacity_rule_test.sql: exit 0, 16 PASS, 0 FAIL
db/tests/03_seed_test.sql: exit 0, 17 PASS, 0 FAIL
db/tests/04_history_rules_test.sql: exit 0, 45 PASS, 0 FAIL
db/tests/05_member_leaving_test.sql: exit 0, 14 PASS, 0 FAIL
db/tests/06_booking_timeline_test.sql: exit 0, 10 PASS, 0 FAIL

$ bash db/tests/capacity_race.sh
== READ COMMITTED (PostgreSQL's default)
Standing bookings in a 1-place session: 1
Capacity held
== REPEATABLE READ
Standing bookings in a 1-place session: 1
Capacity held
== SERIALIZABLE
Standing bookings in a 1-place session: 1
Capacity held
== Control: READ COMMITTED, trigger that does not write the session row
Standing bookings in a 1-place session: 2
OVERBOOKED

$ psql ... -d akoma -f db/tests/05_business_questions_check.sql: exit 0
$ psql ... -d akoma -f db/tests/07_virtual_classes_check.sql: exit 0
$ psql ... -d akoma -f db/queries/business_questions.sql: exit 0
$ psql ... -d akoma -f db/queries/booking_timeline.sql: exit 0

$ mvn test
exit 0
Tests run: 17, Failures: 0, Errors: 0, Skipped: 0 in com.akoma.dao.JdbcBookingDaoTest
Tests run: 13, Failures: 0, Errors: 0, Skipped: 0 in com.akoma.dao.JdbcMemberDaoTest
Tests run: 5, Failures: 0, Errors: 0, Skipped: 0 in com.akoma.db.DatabaseSettingsTest
Tests run: 7, Failures: 0, Errors: 0, Skipped: 0 in com.akoma.db.TransactionsTest
Tests run: 3, Failures: 0, Errors: 0, Skipped: 0 in com.akoma.demo.DemoTest

$ mvn -q compile exec:java
Akoma Fitness Studio front desk demo, run 1796935884, acting as staff member 1
Done. Every saved step names staff member 1 in the history tables.
