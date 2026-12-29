"""Who has drifted away from a group, and who should hear about it (docs/nudges.md).

Only calculations: the bot (nudges.py) and the demo (simulator.py) pass in the
activities and the time. The ideas come from the Orbit Model: weighted activities,
presence against someone's own baseline, and the strength of connections.
"""

import json
from collections import defaultdict
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path

CONFIG_PATH = Path(__file__).with_name("nudges.json")
PRIORITY = {"quiet": 0, "friend": 1, "group": 2}


@dataclass(frozen=True)
class Activity:
    user: str
    at: datetime
    kind: str  # a key of the weights
    id: str = ""
    # Who it was aimed at: the person replied to or reacted to, and those mentioned
    to: tuple[str, ...] = ()
    text: str = ""


@dataclass(frozen=True)
class Nudge:
    to: str
    kind: str  # "quiet", "friend" or "group"
    about: str = ""  # the quiet person, for "friend"


def load_config(overrides: dict | None = None, path: Path = CONFIG_PATH) -> dict:
    config = json.loads(path.read_text())
    for key, value in (overrides or {}).items():
        if key in config and type(value) in (int, float):
            config[key] = value
    return config


def lookback(config: dict) -> timedelta:
    """How far back activities matter."""
    return timedelta(days=config["window_days"] * (1 + config["baseline_weeks"]))


def score(activities: list[Activity], config: dict) -> float:
    """Weights added up, with a limit per day so that one burst doesn't count for much."""
    days: defaultdict = defaultdict(float)
    for activity in activities:
        days[activity.user, activity.at.date()] += config["weights"].get(activity.kind, 0)
    return sum(min(total, config["daily_cap"]) for total in days.values())


def presence(activities: list[Activity], now: datetime, config: dict) -> dict:
    """This window against the usual one, for one person or a whole group.

    `ratio` is None when there isn't enough history to say anything.
    """
    window = timedelta(days=config["window_days"])
    start = now - window
    recent = [a for a in activities if start <= a.at <= now]
    before = [a for a in activities if now - lookback(config) <= a.at < start]
    result = {"score": score(recent, config), "usual": 0.0, "ratio": None, "days_since": None}
    past = [a for a in activities if a.at <= now]
    if not past:
        return result
    result["days_since"] = (now - max(a.at for a in past)).days
    first = min(a.at for a in past)
    # Someone newer than the baseline is compared with the weeks they were there
    weeks = min(config["baseline_weeks"], (start - first) / window)
    if (now - first).days < config["min_history_days"] or weeks < 1:
        return result
    result["usual"] = score(before, config) / weeks
    if result["usual"] >= config["min_baseline"]:
        result["ratio"] = result["score"] / result["usual"]
    return result


def connections(activities: list[Activity], until: datetime, config: dict) -> dict:
    """{person: {other: strength}}, from what happened before `until`."""
    strength: defaultdict = defaultdict(lambda: defaultdict(float))

    def connect(a: str, b: str, value: float, at: datetime) -> None:
        if a == b:
            return
        faded = value * (1 - config["decay_per_month"]) ** ((until - at).days / 30)
        strength[a][b] += faded
        strength[b][a] += faded

    previous = None
    for activity in sorted(activities, key=lambda a: a.at):
        if not until - lookback(config) <= activity.at < until:
            continue
        for other in activity.to:
            connect(activity.user, other, config["direct_strength"], activity.at)
        if activity.kind in ("reaction", "game"):
            continue
        close = timedelta(minutes=config["conversation_minutes"])
        if previous and activity.at - previous.at <= close and previous.user not in activity.to:
            connect(activity.user, previous.user, config["indirect_strength"], activity.at)
        previous = activity
    return {user: dict(others) for user, others in strength.items()}


def assess(
    activities: list[Activity], members: list[str], opted_in: set[str], now: datetime, config: dict
) -> dict:
    """Scores one group and says which nudges it calls for."""
    mine = defaultdict(list)
    for activity in activities:
        if activity.user in members:
            mine[activity.user].append(activity)

    people = {user: presence(mine[user], now, config) for user in members}
    for person in people.values():
        person["quiet"] = person["ratio"] is not None and person["ratio"] < config["quiet_below"]

    everything = [a for user in members for a in mine[user]]
    group = presence(everything, now, config)
    group["quiet"] = group["ratio"] is not None and group["ratio"] < config["group_quiet_below"]

    before = connections(everything, now - timedelta(days=config["window_days"]), config)
    available = [u for u in members if u in opted_in and not people[u]["quiet"]]
    nudges, friends = [], {}
    for user in members:
        if user not in opted_in or not people[user]["quiet"]:
            continue
        nudges.append(Nudge(user, "quiet"))
        ties = before.get(user, {})
        close = sorted((u for u in available if ties.get(u)), key=lambda u: -ties[u])
        friends[user] = [(u, round(ties[u], 1)) for u in close[: config["friends"]]]
        nudges += [Nudge(u, "friend", user) for u, _ in friends[user]]
    if group["quiet"] and available:
        nudges.append(Nudge(max(available, key=lambda u: people[u]["usual"]), "group"))

    return {"people": people, "group": group, "friends": friends, "nudges": nudges}


def pick(
    nudges: list[tuple[str, Nudge]], last_nudged: dict[str, datetime], now: datetime, config: dict
) -> list[tuple[str, Nudge]]:
    """At most one nudge per person in a while, from all their groups.

    Takes and returns (group, nudge) pairs.
    """
    cooldown = timedelta(days=config["cooldown_days"])
    chosen: dict[str, tuple[str, Nudge]] = {}
    for group, nudge in sorted(nudges, key=lambda item: PRIORITY[item[1].kind]):
        last = last_nudged.get(nudge.to)
        if nudge.to not in chosen and (last is None or now - last >= cooldown):
            chosen[nudge.to] = (group, nudge)
    return list(chosen.values())
