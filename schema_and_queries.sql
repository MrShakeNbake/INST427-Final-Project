SET search_path TO mlb_analytics, public;

-- SCHEMA

-- 1. TABLES: the 9 tables used by the app (all 14 are in database_backup.sql)

CREATE TABLE IF NOT EXISTS players (
    playerid TEXT, managerid TEXT, hofid TEXT, birthyear BIGINT, birthmonth BIGINT,
    birthday BIGINT, birthcountry TEXT, birthstate TEXT, birthcity TEXT, deathyear BIGINT,
    deathmonth BIGINT, deathday BIGINT, deathcountry TEXT, deathstate TEXT, deathcity TEXT,
    namefirst TEXT, namelast TEXT, namenote TEXT, namegiven TEXT, namenick TEXT, weight BIGINT,
    height BIGINT, bats TEXT, throws TEXT, debut DATE, finalgame DATE, college TEXT,
    lahman40id TEXT, lahman45id TEXT, retroid TEXT, holtzid TEXT, bbrefid TEXT,
    PRIMARY KEY (playerid)
);
CREATE TABLE IF NOT EXISTS teams_franchises (
    franchid TEXT, franchname TEXT, active TEXT, naassoc TEXT, PRIMARY KEY (franchid)
);
CREATE TABLE IF NOT EXISTS teams (
    yearid BIGINT, lgid TEXT, teamid TEXT, franchid TEXT REFERENCES teams_franchises,
    divid TEXT, rank BIGINT, g BIGINT, ghome NUMERIC(18,4), w BIGINT, l BIGINT, divwin TEXT,
    wcwin TEXT, lgwin TEXT, wswin TEXT, r BIGINT, ab BIGINT, h BIGINT, "2b" BIGINT, "3b" BIGINT,
    hr BIGINT, bb BIGINT, so NUMERIC(18,4), sb NUMERIC(18,4), cs NUMERIC(18,4),
    hbp NUMERIC(18,4), sf NUMERIC(18,4), ra BIGINT, er BIGINT, era NUMERIC(14,4), cg BIGINT,
    sho BIGINT, sv BIGINT, ipouts BIGINT, ha BIGINT, hra BIGINT, bba BIGINT, soa BIGINT,
    e BIGINT, dp NUMERIC(18,4), fp NUMERIC(14,4), name TEXT, park TEXT,
    attendance NUMERIC(18,4), bpf NUMERIC(14,4), ppf NUMERIC(14,4), teamidbr TEXT,
    teamidlahman45 TEXT, teamidretro TEXT, PRIMARY KEY (yearid, teamid)
);
CREATE TABLE IF NOT EXISTS batting (
    playerid TEXT REFERENCES players, yearid BIGINT, stint BIGINT, teamid TEXT, lgid TEXT,
    g BIGINT, g_batting BIGINT, ab NUMERIC(18,4), r NUMERIC(18,4), h NUMERIC(18,4),
    "2b" NUMERIC(18,4), "3b" NUMERIC(18,4), hr NUMERIC(18,4), rbi NUMERIC(18,4),
    sb NUMERIC(18,4), cs NUMERIC(18,4), bb NUMERIC(18,4), so NUMERIC(18,4), ibb NUMERIC(18,4),
    hbp NUMERIC(18,4), sh NUMERIC(18,4), sf NUMERIC(18,4), gidp NUMERIC(18,4),
    g_old NUMERIC(18,4), PRIMARY KEY (playerid, yearid, stint)
);
CREATE TABLE IF NOT EXISTS fielding (
    playerid TEXT REFERENCES players, yearid BIGINT, stint BIGINT, teamid TEXT, lgid TEXT,
    pos TEXT, g BIGINT, gs BIGINT, innouts NUMERIC(18,4), po NUMERIC(18,4), a NUMERIC(18,4),
    e NUMERIC(18,4), dp NUMERIC(18,4), pb NUMERIC(18,4), wp NUMERIC(18,4), sb NUMERIC(18,4),
    cs NUMERIC(18,4), zr NUMERIC(18,4), PRIMARY KEY (playerid, yearid, stint, pos)
);
CREATE TABLE IF NOT EXISTS salaries (
    yearid BIGINT, teamid TEXT, lgid TEXT, playerid TEXT REFERENCES players, salary BIGINT,
    PRIMARY KEY (yearid, teamid, lgid, playerid)
);
CREATE TABLE IF NOT EXISTS schools (
    schoolid TEXT, schoolname TEXT, schoolcity TEXT, schoolstate TEXT, schoolnick TEXT,
    PRIMARY KEY (schoolid)
);
CREATE TABLE IF NOT EXISTS schools_players (
    playerid TEXT REFERENCES players, schoolid TEXT REFERENCES schools, yearmin BIGINT,
    yearmax BIGINT, PRIMARY KEY (playerid, schoolid)
);
CREATE TABLE IF NOT EXISTS hall_of_fame (
    hof_record_id BIGINT, hofid TEXT, yearid BIGINT, votedby TEXT, ballots BIGINT,
    needed BIGINT, votes BIGINT, inducted TEXT, category TEXT, needed_note TEXT,
    PRIMARY KEY (hof_record_id)
);

-- 2. INDEXES

CREATE INDEX IF NOT EXISTS idx_batting_player_year ON batting (playerid, yearid);
CREATE INDEX IF NOT EXISTS idx_fielding_player_year ON fielding (playerid, yearid);
CREATE INDEX IF NOT EXISTS idx_salaries_player_year ON salaries (playerid, yearid);
CREATE INDEX IF NOT EXISTS idx_teams_year_team ON teams (yearid, teamid);
CREATE INDEX IF NOT EXISTS idx_salaries_year_salary ON salaries (yearid, salary);   -- for Query 1
CREATE INDEX IF NOT EXISTS idx_teams_franchise_year ON teams (franchid, yearid);    -- for Query 4


-- 3. CONSTRAINT: salaries can never be negative

ALTER TABLE salaries DROP CONSTRAINT IF EXISTS chk_salaries_nonnegative;
ALTER TABLE salaries ADD CONSTRAINT chk_salaries_nonnegative CHECK (salary >= 0);


-- 4. AUDIT TRAIL: logs every INSERT, UPDATE and DELETE on salaries

CREATE TABLE IF NOT EXISTS salaries_audit (
    audit_id BIGSERIAL PRIMARY KEY,
    action VARCHAR(6) NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by TEXT NOT NULL DEFAULT current_user,
    old_data JSONB,
    new_data JSONB,
    changed_columns TEXT[]
);

CREATE OR REPLACE FUNCTION fn_salaries_audit()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_old JSONB;
    v_new JSONB;
    v_cols TEXT[];
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN v_new := to_jsonb(NEW); END IF;
    IF TG_OP = 'UPDATE' THEN
        SELECT array_agg(n.key ORDER BY n.key) INTO v_cols
        FROM jsonb_each(v_new) AS n
        WHERE n.value IS DISTINCT FROM v_old -> n.key;
    END IF;
    INSERT INTO salaries_audit (action, old_data, new_data, changed_columns)
    VALUES (TG_OP, v_old, v_new, v_cols);
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_salaries_audit ON salaries;
CREATE TRIGGER trg_salaries_audit
    AFTER INSERT OR UPDATE OR DELETE ON salaries
    FOR EACH ROW EXECUTE FUNCTION fn_salaries_audit();

-- Audit test: give the top 2012 salary a $1 raise, then check the log
UPDATE salaries SET salary = salary + 1
WHERE yearid = 2012
  AND playerid = (SELECT playerid FROM salaries WHERE yearid = 2012 ORDER BY salary DESC LIMIT 1);

SELECT audit_id, action, changed_columns,
       old_data ->> 'salary' AS old_salary, new_data ->> 'salary' AS new_salary
FROM salaries_audit
ORDER BY audit_id DESC
LIMIT 1;

-- 5. THE 4 QUERIES

-- QUERY 1: Highest-paid players vs. the league average, and their performance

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
WHERE s.yearid BETWEEN 2000 AND 2012
  AND s.salary > yearly_avg.avg_salary
ORDER BY s.salary DESC
LIMIT 100;


-- QUERY 2: Top N players in a season, ranked by a chosen stat, with each player's, change in that stat from his previous season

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
        CASE CAST('Batting average' AS TEXT)      -- app: :stat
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
WHERE season = 2012
  AND season_rank <= 5
ORDER BY season_rank;


-- QUERY 3: Colleges that produced the most MLB players and Hall of Famers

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
LIMIT 100;


-- QUERY 4: Longest streaks of consecutive winning seasons by franchise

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
HAVING COUNT(*) >= 8
ORDER BY streak_length DESC, streak_win_pct DESC;


-- 6. Optimization (Query 1): run each EXPLAIN ANALYZE and compare


-- BEFORE: original Query 1 (correlated subquery runs for every row), no index
DROP INDEX IF EXISTS idx_salaries_year_salary;

EXPLAIN ANALYZE
SELECT
    s.yearid AS season, p.namefirst, p.namelast, t.name AS team_name, s.salary,
    (SELECT ROUND(AVG(salary), 0) FROM salaries WHERE yearid = s.yearid) AS league_avg_salary,
    b.hr AS home_runs,
    ROUND(b.h::NUMERIC / NULLIF(b.ab, 0), 3) AS batting_avg
FROM salaries s
JOIN players p ON p.playerid = s.playerid
JOIN teams t ON t.yearid = s.yearid AND t.teamid = s.teamid
LEFT JOIN batting b
    ON b.playerid = s.playerid
    AND b.yearid = s.yearid
    AND b.teamid = s.teamid
WHERE s.yearid BETWEEN 2000 AND 2012
  AND s.salary > (SELECT AVG(salary) FROM salaries WHERE yearid = s.yearid)
ORDER BY s.salary DESC
LIMIT 100;


-- AFTER: rewritten Query 1 (averages calculated once, then joined) + index
CREATE INDEX IF NOT EXISTS idx_salaries_year_salary ON salaries (yearid, salary);

EXPLAIN ANALYZE
SELECT
    s.yearid AS season, p.namefirst, p.namelast, t.name AS team_name, s.salary,
    yearly_avg.avg_salary AS league_avg_salary, b.hr AS home_runs,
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
WHERE s.yearid BETWEEN 2000 AND 2012
  AND s.salary > yearly_avg.avg_salary
ORDER BY s.salary DESC
LIMIT 100;