#!/usr/bin/env python3
"""Gives the demo simulator eight weeks of made-up workouts, so that the charts, the history and
the widgets have something to show. Used by record-demo.sh; the app must have been launched once.

    scripts/seed-demo-history.py <simulator udid>
"""
import datetime
import pathlib
import plistlib
import random
import sqlite3
import subprocess
import sys
import uuid

APP = "dev.aibol.formcoach"
CORE_DATA_EPOCH = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)
PENALTY = {"kneesCaveIn": 35, "hipsSagging": 35, "insufficientDepth": 20, "torsoTooFarForward": 20}
ISSUES = {
    "squat": ["insufficientDepth", "kneesCaveIn"],
    "pushUp": ["insufficientDepth", "hipsSagging"],
    "lunge": ["torsoTooFarForward", "insufficientDepth"],
}


def archived(strings):
    """The format SwiftData uses for [String]."""
    uid = plistlib.UID
    array = {"NS.objects": [uid(2 + i) for i in range(len(strings))], "$class": uid(2 + len(strings))}
    array_class = {"$classname": "NSArray", "$classes": ["NSArray", "NSObject"]}
    return plistlib.dumps({
        "$version": 100000, "$archiver": "NSKeyedArchiver", "$top": {"root": uid(1)},
        "$objects": ["$null", array, *strings, array_class],
    }, fmt=plistlib.FMT_BINARY)


def simctl(*arguments, check=True):
    return subprocess.run(["xcrun", "simctl", *arguments], check=check, capture_output=True, text=True).stdout


udid = sys.argv[1]
simctl("terminate", udid, APP, check=False)
group = simctl("get_app_container", udid, APP, "groups").split("\t")[1].splitlines()[0].strip()
store = pathlib.Path(group) / "Library/Application Support/Workouts/workouts.store"
database = sqlite3.connect(store.as_uri() + "?mode=rw", uri=True)
if database.execute("SELECT count(*) FROM ZEXERCISESET").fetchone()[0]:
    sys.exit("The history isn't empty; nothing added")

entity = {name: number for number, name in database.execute("SELECT Z_ENT, Z_NAME FROM Z_PRIMARYKEY")}
last = {"WorkoutSession": 0, "ExerciseSet": 0, "RepRecord": 0}


def insert(name, **columns):
    last[name] += 1
    row = {"Z_PK": last[name], "Z_ENT": entity[name], "Z_OPT": 1} | columns
    database.execute(
        f"INSERT INTO Z{name.upper()} ({', '.join(row)}) VALUES ({', '.join('?' * len(row))})", list(row.values())
    )
    return last[name]


pick = random.Random(7)
now = datetime.datetime.now().astimezone()
monday = (now - datetime.timedelta(days=now.weekday())).replace(hour=19, minute=10, second=0, microsecond=0)
for week in range(8):
    # More work and fewer mistakes from week to week.
    for day in [0, 2, 4] if week >= 3 else [1, 4]:
        start = monday + datetime.timedelta(weeks=week - 7, days=day, minutes=pick.randint(0, 40))
        if start + datetime.timedelta(minutes=10) > now:
            continue
        begin = (start - CORE_DATA_EPOCH).total_seconds()
        session = insert("WorkoutSession", ZID=uuid.uuid4().bytes, ZSTARTEDAT=begin, ZENDEDAT=begin + 420)
        for order, exercise in enumerate(ISSUES):
            count = 7 + week // 2 + pick.randint(0, 2)
            reps = []
            for _ in range(count):
                is_bad = pick.random() < 0.62 - 0.065 * week
                reps.append([pick.choices(ISSUES[exercise], [2, 1])[0]] if is_bad else [])
            scores = [100 - sum(PENALTY[issue] for issue in issues) for issues in reps]
            set_start, length = begin + 140 * order, 2.6 * count
            number = insert(
                "ExerciseSet", ZID=uuid.uuid4().bytes, ZSESSION=session, ZEXERCISERAWVALUE=exercise, ZORDER=order,
                ZSTARTEDAT=set_start, ZENDEDAT=set_start + length, ZDURATION=length,
                ZSCORE=(2 * sum(scores) + count) // (2 * count),
            )
            for index, issues in enumerate(reps):
                insert(
                    "RepRecord", ZEXERCISESET=number, ZINDEX=index + 1, ZSTARTTIME=2.6 * index, ZDURATION=1.8,
                    ZSCORE=scores[index], ZISSUERAWVALUES=archived(issues),
                )
for name, maximum in last.items():
    database.execute("UPDATE Z_PRIMARYKEY SET Z_MAX = ? WHERE Z_NAME = ?", (maximum, name))
database.commit()
database.close()
print(f"Added {last['ExerciseSet']} sets in {last['WorkoutSession']} workouts")
