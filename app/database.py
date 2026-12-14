# database.py - connects the Streamlit app to PostgreSQL and runs our queries.
# Every value from the user is passed as a :parameter, never pasted into the
# SQL, which prevents SQL injection.

import pandas as pd
import streamlit as st
from sqlalchemy import create_engine, text


@st.cache_resource
def get_engine():
    # search_path tells Postgres to look in the mlb_analytics schema
    return create_engine(
        st.secrets["postgres"]["url"],
        connect_args={"options": "-csearch_path=mlb_analytics,public"},
    )


engine = get_engine()



# QUERY 1: Highest-paid players vs. league average 

Q1_SQL = """
SELECT
    s.yearid AS season,p.namefirst,p.namelast,t.name AS team_name,s.salary,
    yearly_avg.avg_salary AS league_avg_salary,b.hr AS home_runs,
    ROUND(b.h::NUMERIC / NULLIF(b.ab, 0), 3) AS batting_avg
FROM salaries s
JOIN players p ON p.playerid = s.playerid
JOIN teams t ON t.yearid = s.yearid AND t.teamid = s.teamid
JOIN (
    SELECT yearid, ROUND(AVG(salary), 0) AS avg_salary
    FROM salaries
    GROUP BY yearid
) AS yearly_avg ON yearly_avg.yearid = s.yearid
LEFT JOIN batting b
    ON b.playerid = s.playerid
    AND b.yearid = s.yearid
    AND b.teamid = s.teamid
WHERE s.yearid BETWEEN :start_year AND :end_year
  AND s.salary > yearly_avg.avg_salary
ORDER BY s.salary DESC
LIMIT :top_n;
"""


@st.cache_data(ttl=300)
def load_query1(start_year, end_year, top_n):
    params = {"start_year": start_year, "end_year": end_year, "top_n": top_n}
    return pd.read_sql(text(Q1_SQL), engine, params=params)



# QUERY 2: Top N players in a season, ranked by a chosen stat

Q2_SQL = """
WITH batting_totals AS (
    SELECT yearid, playerid,
        SUM(ab) AS at_bats,
        SUM(h) AS hits,
        SUM(hr) AS home_runs,
        SUM(rbi) AS rbi
    FROM batting
    GROUP BY yearid, playerid
),
fielding_totals AS (
    SELECT yearid, playerid,
        SUM(po) AS putouts,
        SUM(a) AS assists,
        SUM(e) AS errors
    FROM fielding
    GROUP BY yearid, playerid
),
player_seasons AS (
    SELECT
        b.yearid AS season, b.playerid, p.namefirst, p.namelast,
        ROUND(b.hits::NUMERIC / NULLIF(b.at_bats, 0), 3) AS batting_avg,
        b.home_runs, b.rbi, b.hits,
        f.putouts, f.assists,
        ROUND((f.putouts + f.assists)::NUMERIC
              / NULLIF(f.putouts + f.assists + f.errors, 0), 3) AS fielding_pct
    FROM batting_totals b
    JOIN players p ON p.playerid = b.playerid
    LEFT JOIN fielding_totals f ON f.playerid = b.playerid AND f.yearid = b.yearid
    WHERE b.at_bats >= 300
),
chosen_stat AS (
    SELECT *,
        CASE CAST(:stat AS TEXT)
            WHEN 'Home runs' THEN home_runs
            WHEN 'RBI' THEN rbi
            WHEN 'Hits' THEN hits
            WHEN 'Putouts' THEN putouts
            WHEN 'Assists' THEN assists
            WHEN 'Fielding percentage' THEN fielding_pct
            ELSE batting_avg
        END AS stat_value
    FROM player_seasons
),
ranked AS (
    SELECT *,
        RANK() OVER (PARTITION BY season ORDER BY stat_value DESC NULLS LAST) AS season_rank,
        stat_value - LAG(stat_value) OVER (PARTITION BY playerid ORDER BY season) AS change_from_last_season
    FROM chosen_stat
)
SELECT
    season_rank, namefirst, namelast, stat_value, change_from_last_season,
    batting_avg, home_runs, rbi, hits, putouts, assists, fielding_pct
FROM ranked
WHERE season = :season
  AND season_rank <= :top_n
ORDER BY season_rank;
"""


@st.cache_data(ttl=300)
def load_query2(season, top_n, stat):
    params = {"season": season, "top_n": top_n, "stat": stat}
    return pd.read_sql(text(Q2_SQL), engine, params=params)



# QUERY 3: Colleges with the most MLB players and Hall of Famers 

Q3_SQL = """
WITH college_players AS (
    SELECT DISTINCT schoolid, playerid
    FROM schools_players
),
hof_players AS (
    SELECT DISTINCT RTRIM(hofid, 'h') AS playerid
    FROM hall_of_fame
    WHERE inducted = 'Y'
      AND category = 'Player'
)
SELECT
    RANK() OVER (ORDER BY COUNT(h.playerid) DESC) AS hof_rank,
    s.schoolid,
    s.schoolname AS college_name,
    s.schoolcity AS city,
    s.schoolstate AS state,
    COUNT(cp.playerid) AS total_mlb_players,
    COUNT(h.playerid) AS hall_of_fame_players
FROM schools s
JOIN college_players cp ON cp.schoolid = s.schoolid
LEFT JOIN hof_players h ON h.playerid = cp.playerid
GROUP BY s.schoolid, s.schoolname, s.schoolcity, s.schoolstate
ORDER BY hall_of_fame_players DESC, total_mlb_players DESC
LIMIT :top_n;
"""


@st.cache_data(ttl=300)
def load_query3(top_n):
    return pd.read_sql(text(Q3_SQL), engine, params={"top_n": top_n})



# QUERY 4: Longest streaks of winning seasons 

Q4_SQL = """
WITH RECURSIVE streaks AS (
    -- Start: a winning season where the year before was NOT a winning season
    SELECT
        t.franchid,
        t.yearid AS start_year,
        t.yearid AS current_year,
        t.w,
        t.l,
        1 AS seasons_in_streak
    FROM teams t
    WHERE t.w > t.l
      AND NOT EXISTS (
          SELECT 1
          FROM teams prev
          WHERE prev.franchid = t.franchid
            AND prev.yearid = t.yearid - 1
            AND prev.w > prev.l
      )

    UNION ALL


    SELECT
        s.franchid, s.start_year, t.yearid, t.w, t.l, s.seasons_in_streak + 1
    FROM streaks s
    JOIN teams t ON t.franchid = s.franchid AND t.yearid = s.current_year + 1
    WHERE t.w > t.l
)
SELECT
    f.franchname AS franchise_name,
    s.start_year,
    MAX(s.current_year) AS end_year,
    COUNT(*) AS streak_length,
    SUM(s.w) AS total_wins,
    SUM(s.l) AS total_losses,
    ROUND(SUM(s.w)::NUMERIC / (SUM(s.w) + SUM(s.l)), 3) AS streak_win_pct
FROM streaks s
JOIN teams_franchises f ON f.franchid = s.franchid
GROUP BY f.franchid, f.franchname, s.start_year
HAVING COUNT(*) >= :min_streak
ORDER BY streak_length DESC, streak_win_pct DESC;
"""


@st.cache_data(ttl=300)
def load_query4(min_streak):
    return pd.read_sql(text(Q4_SQL), engine, params={"min_streak": min_streak})



# AUDIT LOG: changes recorded by the salaries audit trigger


AUDIT_SQL = """
SELECT
    audit_id,
    action,
    changed_at,
    changed_by,
    COALESCE(new_data ->> 'playerid', old_data ->> 'playerid') AS playerid,
    COALESCE(new_data ->> 'yearid',   old_data ->> 'yearid')   AS season,
    old_data ->> 'salary' AS old_salary,
    new_data ->> 'salary' AS new_salary,
    changed_columns
FROM salaries_audit
WHERE (:action = 'All' OR action = :action)
ORDER BY audit_id DESC
LIMIT 50;
"""


def load_audit_log(action):
    # not cached, so it always shows the newest changes
    return pd.read_sql(text(AUDIT_SQL), engine, params={"action": action})