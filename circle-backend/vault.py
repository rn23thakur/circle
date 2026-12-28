"""Finds the folder for a document in the vault.

The app (fluffychat/lib/circle/vault/) sends a scan or file here, but only when the person
lets Circle choose the folder. This service asks Sarvam's Document API what kind of document
it is and answers {"folder": "identity", "name": "Aadhaar card"}. Nothing is stored here: the
app itself saves the document in Synapse.
"""

import os
import sys
import threading

from sarvam import Sarvam
from service import SignIn, make_handler, serve

PORT = 8092
PATH = "/vault/classify"
MAX_BYTES = 20 * 1024 * 1024  # nginx/app.conf and web/scanner.js have the same limit
MAX_JOBS = 4  # at the same time
MAX_NAME = 60
FILE_TYPES = {"application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png"}

OTHER = "other"

# What Sarvam chooses from, 20 at most: type, folder, what belongs to it. The type becomes the
# document's name. The app has the same folders in lib/circle/vault/vault_document.dart.
TYPES = [
    ("Aadhaar card", "identity", "Indian Aadhaar card or letter from UIDAI, 12-digit number"),
    ("PAN card", "identity", "Permanent Account Number card of the Income Tax Department"),
    ("Passport", "identity", "Passport of any country, its photo page or address page"),
    ("Driving licence", "identity", "Licence that allows a person to drive"),
    ("Voter ID card", "identity", "Voter card (EPIC) of the Election Commission of India"),
    ("Birth or marriage certificate", "identity",
     "Certificate of a birth, marriage or death, or a caste, income or residence certificate"),
    ("Bank document", "money", "Bank statement, passbook, cheque, deposit or loan paper"),
    ("Tax document", "money", "Income tax return, Form 16, GST or property tax paper"),
    ("Utility bill", "bills", "Bill for electricity, water, gas, phone, internet or a card"),
    ("Invoice or receipt", "bills", "Invoice, shop or restaurant receipt, proof of payment"),
    ("Warranty card", "bills", "Warranty or guarantee of a product, or its manual"),
    ("Insurance policy", "insurance", "Health, life, vehicle or home insurance paper"),
    ("Prescription", "health", "A doctor's list of medicines for a patient"),
    ("Medical report", "health", "Lab result, scan, discharge summary or vaccination record"),
    ("Mark sheet", "education", "Marks or grades of a school, board or university"),
    ("Certificate", "education", "Degree, diploma, course or participation certificate, school ID"),
    ("Property or rent paper", "home", "Sale deed, rent agreement, house plan, society paper"),
    ("Vehicle paper", "vehicle", "Registration certificate (RC), pollution certificate, service bill"),
    ("Ticket or booking", "travel", "Train, flight or bus ticket, hotel booking, visa, itinerary"),
    ("Job document", "work", "Offer letter, payslip, contract, resume or experience letter"),
]  # fmt: skip
FOLDERS = {name: folder for name, folder, _ in TYPES}


def choose(result) -> dict:
    """Turns Sarvam's decision into a folder and a name. The name is None if it has no idea."""
    if result.type in FOLDERS:
        return {"folder": FOLDERS[result.type], "name": result.type}
    suggested = result.suggested_type.name if result.suggested_type else None
    name = " ".join((suggested or "").replace("_", " ").split())[:MAX_NAME]
    return {"folder": OTHER, "name": name[:1].upper() + name[1:] or None}


class Vault:
    def __init__(self, classify):
        """`classify` asks Sarvam, see sarvam.py."""
        self.classify = classify
        self.jobs = threading.Semaphore(MAX_JOBS)

    def sort(self, data: bytes, file_type: str) -> dict:
        with self.jobs:
            types = [(name, description) for name, _, description in TYPES]
            # The real file name can hold private details, and isn't needed
            file = (f"document.{FILE_TYPES[file_type]}", data, file_type)
            return choose(self.classify(file, types))


def main() -> None:
    if not os.environ.get("SARVAM_API_KEY"):
        print("Documents are not sorted. Add SARVAM_API_KEY to .env")
        sys.exit(0)
    sign_in = SignIn(os.environ.get("HOMESERVER_URL", "http://synapse:8008"))
    vault = Vault(Sarvam().classify)
    serve(PORT, make_handler(PATH, FILE_TYPES, MAX_BYTES, sign_in, vault.sort))


if __name__ == "__main__":
    main()
