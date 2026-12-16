"""Builds web/team.html from src/team_page.template.html plus the styles and helper
functions in web/weekly.html, so the two pages share one copy of that logic.
Run after changing either:  python3 src/build_team_page.py
"""
import sys,re
src=open("src/team_page.template.html").read(); wk=open("web/weekly.html").read()
def between(a,b,inclusive_a=True):
    i=wk.index(a); j=wk.index(b,i+len(a)); return wk[i:j]
style=wk[wk.index("<style>")+len("<style>\n"):wk.index("</style>")]
parts={
 "STYLE":style.rstrip("\n"),
 "TEAMS":between("  const TEAMS = {","  // 2026 regular season").rstrip()+"\n",
 "HELPERS":between("  /* ---------------- helpers ---------------- */","  async function getJSON"),
 "DATA":between("  async function getJSON","  /* ---------------- data loading"),
 "STATS":between("  async function loadWeekStats","  function scoreWeek"),
 "COPY":between("  async function copyText",'  document.getElementById("games").addEventListener("click", async e => {'),
 "THEME":between("  /* ---- theme","  boot();"),
}
for k,v in parts.items():
    assert "{{"+k+"}}" in src, k
    src=src.replace("{{"+k+"}}",v)
assert "{{" not in src
open("web/team.html","w").write(src)
print("ok", len(src))
