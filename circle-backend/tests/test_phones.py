import json

import pytest
from phones import LIMITS, Phones, normalize

PRIYA, ROHAN = "@priya:x", "@rohan:x"


@pytest.mark.parametrize("text", [
    "9876543210", "98765 43210", "+91 98765-43210", "098765 43210", "0091 9876543210",
    "919876543210", "(+91) 98765.43210", "९८७६५४३२१०", "\u202a+91 98765 43210\u202c",
])  # fmt: skip
def test_all_ways_to_write_a_number(text):
    assert normalize(text) == "+919876543210"


def test_other_countries_need_their_code():
    assert normalize("+1 (415) 555-0132") == "+14155550132"
    assert normalize("+44 20 7946 0958") == "+442079460958"


@pytest.mark.parametrize("text", [
    "", "98765", "987654321", "1234567890", "98765432100", "+91 12345 67890", "98765x43210",
    "+0123456789", "9" * 60, "98765+43210", None, 9876543210,
])  # fmt: skip
def test_not_a_number(text):
    assert normalize(text) is None


@pytest.fixture
def ask(tmp_path):
    phones = Phones(str(tmp_path / "phones.db"))
    return lambda user, do, **more: phones.answer(json.dumps({"do": do, **more}).encode(), user)


def test_find_someone(ask):
    assert ask(PRIYA, "mine") == {"number": None}
    saved = ask(PRIYA, "set", number="98765 43210", name="Priya", avatar="mxc://x/y")
    assert saved == {"number": "+919876543210"}
    person = {"user_id": PRIYA, "display_name": "Priya", "avatar_url": "mxc://x/y"}
    assert ask(ROHAN, "find", number="+919876543210") == {"person": person}
    assert ask(ROHAN, "find", number="98765 4321") == {"person": None}
    assert ask(ROHAN, "find", number="98765 43211") == {"person": None}


def test_name_and_picture_stay_up_to_date(ask):
    ask(PRIYA, "set", number="9876543210", name="Priya")
    ask(PRIYA, "mine", name="Priya Sharma", avatar="https://evil.example/x.png")
    person = ask(ROHAN, "find", number="9876543210")["person"]
    assert (person["display_name"], person["avatar_url"]) == ("Priya Sharma", None)


def test_a_number_belongs_to_one_person(ask):
    ask(PRIYA, "set", number="9876543210")
    assert ask(ROHAN, "set", number="+91 9876543210") == {"error": "taken"}
    ask(PRIYA, "set", number="9876543211")  # frees the old one
    assert ask(ROHAN, "set", number="9876543210") == {"number": "+919876543210"}
    assert ask(PRIYA, "remove") == {"number": None}
    assert ask(ROHAN, "find", number="9876543211") == {"person": None}


def test_nobody_can_try_out_many_numbers(ask):
    most = LIMITS[0][1]
    for i in range(most):
        assert "person" in ask(ROHAN, "find", number=str(9876500000 + i))
    assert ask(ROHAN, "find", number="9876543210") == {"error": "slow-down"}
    assert ask(ROHAN, "set", number="9876543210") == {"error": "slow-down"}
    assert "person" in ask(PRIYA, "find", number="9876543210")


def test_typing_does_not_count(ask):
    for _ in range(200):
        ask(ROHAN, "find", number="98765")
    assert "person" in ask(ROHAN, "find", number="9876543210")
