# MLB Analytics Dashboard

A PostgreSQL + Streamlit app designed for exploring MLB history (1871–2012) by using the Lahman Baseball Database. The app is built for fans, analysts and potenial MLB front offices who want quick answers regarding players, salaries, colleges and franchises.

**INST 427 Final Project** · Team: Jason Harrington, Nathan Karasayev, Ashwin Pugazhendhi, Shane Truster (Group 8)

## What the dashboard answers

1. **Salary vs. performance:** which players earned the most above the league average, and how they played?
2. **Top players in a season:** rank qualifying players by batting average, home runs, RBI, hits, putouts, assists or fielding %.
3. **College pipelines:** shows which colleges have produced the most MLB players and Hall of Famers?
4. **Franchise dynasties:** shows the longest streaks of consecutive winning seasons by franchises.

The app also shows an **audit log** of every change to the `salaries` table, recorded automatically by a trigger.

## Setup

Restore the database in pgAdmin:
    Right click Databases -> Create -> Database... name it "INST427Project", and then click save
    Right-click on the new database -> Query Tool
    Click Open File, then choose "database_backup.sql", and click Execute
    When it states "Query returned successfully", then right-click the database -> Refresh. The tables should appear under Schema -> mlb_analytics -> Tables

Or from the terminal
Step 1: Install backup
psql -U postgres -d INST427Project -f database_backup.sql

Step 2: Install Packages
pip install -r requirements.txt

Step 3: Add password in .streamlit/secrets.toml, replace "YOUR_PASSWORD"
url = "postgresql+psycopg://postgres:YOUR_PASSWORD@localhost:5432/INST427Project"

Step 4: Run the app
streamlit run app/main.py


## Files

| File | Contents |
| `schema_and_queries.sql` | Tables, indexes, constraint, audit trigger, the 4 queries, optimization |
| `database_backup.sql` | Full database backup (pg_dump) |
| `app/main.py` | Streamlit dashboard |
| `app/database.py` | Database connection and parameterized queries |
| `report.pdf` | Project report with ERD |

## Data source

Lahman, Sean. *Lahman Baseball Database.* SABR. https://sabr.org/lahman-database/