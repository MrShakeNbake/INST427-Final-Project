# main.py - MLB Analytics dashboard
# Run from the project folder:  streamlit run app/main.py

import streamlit as st

import database as db

ERROR_MSG = "Sorry, this section could not load data from the database. Please try again."
EMPTY_MSG = "No results match these filters. Try a different setting."

st.set_page_config(page_title="MLB Analytics Dashboard", layout="wide")
st.title("MLB Analytics Dashboard")
st.write("Explore MLB history using the Lahman Baseball Database. "
         "The app interface is simple; SQL does the analytical work.")



# QUERY 1: Salary vs. performance

st.subheader("1. Highest-paid players vs. the league average")
st.write("Who earned the most above the league average, and how did they perform?")

start_year, end_year = st.slider("Seasons", 1985, 2012, (2000, 2012))
top_n = st.slider("Show top players", 5, 50, 25)

try:
    df1 = db.load_query1(start_year, end_year, top_n)
    if df1.empty:
        st.info(EMPTY_MSG)
    else:
        df1["player"] = df1["namefirst"] + " " + df1["namelast"] + " (" + df1["season"].astype(str) + ")"
        st.metric("Players shown", len(df1))
        st.bar_chart(df1, x="player", y="salary")
        st.dataframe(df1)
except Exception:
    st.error(ERROR_MSG)



# QUERY 2: Top hitters and fielders in a season

st.subheader("2. Top players in a season")
st.write("Pick a season, how many players to show, and the stat to rank by "
         "(players with 300+ at-bats). The change column compares each player "
         "with his previous season in the same stat.")

season = st.slider("Season", 1871, 2012, 2012)
top_players = st.slider("How many players", 3, 25, 5)
stat = st.selectbox("Rank players by",
                    ["Batting average", "Home runs", "RBI", "Hits",
                     "Putouts", "Assists", "Fielding percentage"])

try:
    df2 = db.load_query2(season, top_players, stat)
    if df2.empty:
        st.info(EMPTY_MSG)
    else:
        df2["player"] = df2["namefirst"] + " " + df2["namelast"]
        st.write(f"Top {top_players} players by {stat.lower()} in {season}")
        st.bar_chart(df2, x="player", y="stat_value")
        st.dataframe(df2)
except Exception as e:
    st.error(ERROR_MSG)
    print("DATABASE ERROR:", e)   



# QUERY 3: Colleges that produce MLB players and Hall of Famers

st.subheader("3. Colleges that produce MLB players and Hall of Famers")

top_colleges = st.slider("Show top colleges", 5, 50, 25)

try:
    df3 = db.load_query3(top_colleges)
    if df3.empty:
        st.info(EMPTY_MSG)
    else:
        st.bar_chart(df3, x="college_name", y="hall_of_fame_players")
        st.dataframe(df3)
except Exception:
    st.error(ERROR_MSG)



# QUERY 4: Longest winning streaks

st.subheader("4. Longest streaks of winning seasons by franchise")

min_streak = st.slider("Minimum streak length (seasons)", 3, 20, 8)

try:
    df4 = db.load_query4(min_streak)
    st.metric("Streaks found", len(df4))
    if df4.empty:
        st.info(EMPTY_MSG)
    else:
        df4["streak"] = df4["franchise_name"] + " " + df4["start_year"].astype(str)
        st.bar_chart(df4, x="streak", y="streak_length")
        st.dataframe(df4)
except Exception:
    st.error(ERROR_MSG)



# AUDIT LOG

st.subheader("Audit log: changes to the salaries table")
st.write("Filled in automatically by a database trigger every time a salary "
         "is added, updated or deleted.")

action = st.selectbox("Change type", ["All", "INSERT", "UPDATE", "DELETE"])

try:
    audit = db.load_audit_log(action)
    st.metric("Changes shown", len(audit))
    if audit.empty:
        st.info("No changes have been logged yet.")
    else:
        st.dataframe(audit)
except Exception:
    st.error(ERROR_MSG)